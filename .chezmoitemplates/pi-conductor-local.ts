import conductor from "./pi-extension/subagents/index.ts";
import { homedir } from "node:os";
import { join } from "node:path";

export default function local(pi: Parameters<typeof conductor>[0]) {
  const home = homedir();
  const personal = join(home, ".pi", "agent");
  if ((process.env.PI_CODING_AGENT_DIR ?? personal) === personal &&
      process.env.PI_CONDUCTOR_PROFILES === undefined && process.env.PI_CONDUCTOR_STATE === undefined) {
    process.env.PI_CONDUCTOR_PROFILES = join(home, ".config/pi-conductor/project-profiles.json");
    process.env.PI_CONDUCTOR_STATE = join(home, ".local/state/pi-conductor");
    process.env.PI_CONDUCTOR_PREFERENCES ??= join(home, ".config/pi-conductor/preferences.json");
  }
  return conductor(pi);
}
