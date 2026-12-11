import { getBuiltinClassifierModels, getBuiltinModels } from "@earendil-works/pi-ai/providers/all";
import { getAgentDir, type ExtensionAPI } from "@earendil-works/pi-coding-agent";
import { join } from "node:path";
import { registerCatalog } from "./catalog.ts";

export default function (pi: ExtensionAPI) {
  registerCatalog(pi, [
    ...getBuiltinModels("github-copilot"),
    ...getBuiltinClassifierModels("github-copilot"),
  ], join(getAgentDir(), "copilot-model-metadata.json"));
}
