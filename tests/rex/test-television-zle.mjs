// Opt-in real Rex + Television check. All input goes to a disposable server.
import assert from 'node:assert/strict';
import { execFileSync, spawn } from 'node:child_process';
import { copyFileSync, existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { setTimeout as delay } from 'node:timers/promises';
import { once } from 'node:events';

const root = mkdtempSync('/tmp/rex-check-');
const endpoint = `unix://${root}/sock`;
const env = { HOME: root, TMPDIR: root, XDG_CONFIG_HOME: root, XDG_DATA_HOME: root,
  XDG_STATE_HOME: root, PATH: process.env.PATH, LANG: 'en_US.UTF-8' };
const rex = execFileSync('/usr/bin/which', ['rex'], { encoding: 'utf8' }).trim();
const flags = ['-S', endpoint, '--autostart=false', '--timeout', '3s'];
const run = (...args) => execFileSync(rex, [...flags, ...args], {
  env, encoding: 'utf8', timeout: 5000, stdio: ['ignore', 'pipe', 'pipe'],
});
async function until(fn) {
  for (let i = 0; i < 60; ++i) {
    const result = fn();
    if (result) return result;
    await delay(50);
  }
  throw new Error(`Timed out: ${fn}`);
}

const path = 'café space:42:$file';
const contents = "a'b $(echo literal)\nsecond\n";
const cwd = `${root}/work`;
mkdirSync(cwd);
writeFileSync(`${cwd}/${path}`, contents);
writeFileSync(`${root}/init.lua`, '');
const server = spawn(rex, ['server', 'run', '--listen', endpoint, '--socket-mode', '0600',
  '--state-dir', root, '--config', `${root}/init.lua`, '--no-fs', '--restore=false'],
  { env: { ...env, PATH: '/bin:/usr/bin' }, stdio: 'ignore' });
try {
  const identity = await until(() => {
    try { return JSON.parse(run('whoami', '--json')); } catch { return false; }
  });
  assert.equal(identity.pid, server.pid);
  assert.equal(identity.endpoint, endpoint);
  const source = fileURLToPath(new URL('../../dot_config/', import.meta.url));
  mkdirSync(root+'/.config/rex', {recursive:true});
  copyFileSync(source+'rex/television.lua',root+'/.config/rex/television.lua');
  writeFileSync(root+'/.zshrc', `
    autoload -Uz compinit; compinit -D
    export ZSH=$HOME
    mkdir "$HOME/functions"; touch "$HOME/functions/test-function"
    source "$TEST_CONFIG/config.zsh"
    source "$TEST_CONFIG/config/tv.zsh"
    PROMPT='READY> '
    capture() { print -rn -- "$LBUFFER|$RBUFFER" > "$HOME/draft"; }
    zle -N capture
    bindkey '^G' capture
    bindkey -s '^[.' 'dot'
    bindkey -s '^[1' 'one'
    bindkey -s '^_' 'undo'
  `);
  const session = JSON.parse(run('new','ZLE','--json','--cwd',cwd,'--env','REX_SERVER='+endpoint,
    '--env','PATH='+process.env.PATH,'--env','TEST_CONFIG='+source+'private_zsh',
    '--env','EDITOR=nvim','--shell=none','--','/bin/zsh','-di'));
  const block = session.initial_windows[0].block_ids[0];
  const view = () => JSON.parse(run('session','inspect',session.session_id,'--json')).windows[0];
  const screen = b => run('capture','-b',b,'--trim');
  const key = (...keys) => run('send-key','-b',block,...keys);
  async function capture() {
    rmSync(root+'/draft',{force:true});
    key('ctrl+g');
    await until(()=>existsSync(root+'/draft'));
    return readFileSync(root+'/draft','utf8');
  }
  try {
    await until(()=>screen(block).includes('READY>'));
    run('send','-b',block,'echo x');
    key('left');
    assert.equal(await capture(),'echo |x');
    for(const [shortcut,answer,invalid] of [
      ['ctrl+f','escape'], ['ctrl+shift+f','escape'],
      ['ctrl+f','enter'], ['ctrl+shift+f','enter'],
      ['ctrl+shift+f','enter',Buffer.from([0])],
      ['ctrl+shift+f','enter',Buffer.from([255])],
      ['ctrl+shift+f','enter','a'.repeat(65537)],
    ]) {
      if (invalid) writeFileSync(`${cwd}/${path}`, invalid);
      key(shortcut);
      const popup = await until(()=>{const w=view();return w.layers.length===2 && w.focused_block_id!==block && w.focused_block_id});
      await until(()=>screen(popup).includes('café'));
      if (shortcut === 'ctrl+f' && answer === 'enter') await delay(3500);
      run('send-key','-b',popup,answer);
      await until(()=>view().focused_block_id===block);
      const actual=await capture();
      console.log(shortcut,answer,JSON.stringify(actual));
      assert.ok(actual.startsWith('echo ') && actual.endsWith('|x'));
      if(answer==='escape' || invalid) assert.equal(actual,'echo |x');
      else {
        const decoded=execFileSync('/bin/zsh',['-fc','v=$1; print -rn -- ${(Q)v}','test',actual.slice(5,-2)],{encoding:'utf8'});
        assert.equal(decoded,shortcut==='ctrl+f'?path:contents);
        key('ctrl+c');
        await delay(100);
        run('send','-b',block,'echo x');key('left');
      }
    }
    key('ctrl+a');
    assert.equal(await capture(), '|echo x');
    key('ctrl+e');
    assert.equal(await capture(), 'echo x|');
    run('send','-b',block,' "quoted');
    key('ctrl+shift+f');
    assert.equal(await capture(), 'echo x "quoted|');
    key('ctrl+c');
    await delay(100);
    assert.equal(await capture(), '|');
    key('alt+.','alt+1','ctrl+/');
    assert.equal(await capture(), 'dotoneundo|');
    key('ctrl+c');
    await delay(100);
    run('send','-b',block,'vi-mode');
    key('escape');
    await delay(500);
    key('ctrl+c');
    await delay(100);
    assert.equal(await capture(), '|');
    run('send','-b',block,'/bin/sleep 10');
    key('enter');
    await delay(200);
    // A leaked extended keyboard mode would send CSI u instead of SIGINT.
    key('ctrl+c');
    await delay(200);
    assert.equal(await capture(), '|');
    console.log('PASS: draft, cursor, invalid content, quote guard, vi mode and child SIGINT');
  } catch(error) {console.error(screen(block).slice(-1300));throw error;}
} finally {
  if (server.exitCode === null && !server.signalCode) {
    const exit = once(server, 'exit');
    server.kill();
    await exit;
  }
  rmSync(root, { recursive: true, force: true });
}
