import { fileURLToPath } from "node:url";
import { apply as applySkillFilesystem } from "@deepseek-ai/dsh-skill-filesystem";

const providerName = "powershell-skills";
const skillsRoot = fileURLToPath(new URL("./adapters/dsh/", import.meta.url));

export const name = providerName;
export const inject = ["skills"];

export function apply(ctx) {
  applySkillFilesystem(ctx, {
    providerName,
    includeDefaultRoots: false,
    bundledSkillDir: skillsRoot,
    watch: false,
  });
}