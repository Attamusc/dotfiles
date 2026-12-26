// Serve Pi's todo list for this repository to Claude Code. Pi's own modules
// choose the store and run the server, so both agents share one list and one
// locking protocol.
import { homedir } from "node:os";
import { join } from "node:path";
import { pathToFileURL } from "node:url";

const pi = join(homedir(), ".pi");
const load = (name) => import(pathToFileURL(join(pi, "agent/extensions/todos", name)).href);

try {
  const { TODO_SCOPE_CWD: cwd, PI_TODO_PATH: override = "", CLAUDE_CODE_SESSION_ID: session } = process.env;
  if (!session) throw new Error("CLAUDE_CODE_SESSION_ID is not set");
  const { migrateLegacyTodos, resolveTaskStore } = await load("scope.ts");
  const { loadTaskPackage } = await load("package.mjs");
  const { launchTaskMcp } = await load("mcp.mjs");

  // The server needs an existing store. Prepare it as Pi's session start does,
  // but leave deleting old closed todos to Pi.
  const history = join(pi, "history");
  if (!override.trim()) {
    // This throws when another checkout with the same directory name owns the
    // unscoped alias. The scoped store used below is unaffected.
    await migrateLegacyTodos(cwd, history).catch((error) => console.error(`shared-todos: ${error.message}`));
  }
  const { initializeStore } = await loadTaskPackage("core");
  await initializeStore(resolveTaskStore(cwd, override, history));

  await launchTaskMcp([
    "--scope-cwd", cwd,
    `--store-override=${override}`,
    "--actor", `claude-${session}`,
    "--actions", "list,list-all,get,create,update,append,claim,release",
  ]);
} catch (error) {
  console.error(`shared-todos: ${error.message}`);
  process.exitCode = 1;
}
