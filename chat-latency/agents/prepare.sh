#!/usr/bin/env bash
# Copies the shared spec (knowledge, skills, system prompt) into each framework's agent, so
# all three are built from the same files. Skills get the same frontmatter description in
# every framework: the "Use this skill when ..." line each one opens with.
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
shared="$here/../../shared"

skill_with_frontmatter() {
  local src="$1"
  local description
  description="$(grep -m1 '^Use this skill when' "$src")"
  printf -- '---\ndescription: %s\n---\n' "$description"
  cat "$src"
}

# Stream: an agent directory, synced to the router.
rm -rf "$here/stream/agent/knowledge" "$here/stream/agent/skills"
mkdir -p "$here/stream/agent/knowledge" "$here/stream/agent/skills"
cp "$shared"/knowledge/*.md "$here/stream/agent/knowledge/"
cp "$here/instructions.md" "$here/stream/agent/instructions.md"

# eve: agent/skills is a discovered slot; knowledge is read by the search tool at start.
rm -rf "$here/eve/agent/skills" "$here/eve/knowledge"
mkdir -p "$here/eve/agent/skills" "$here/eve/knowledge"
cp "$shared"/knowledge/*.md "$here/eve/knowledge/"
cp "$here/instructions.md" "$here/eve/agent/instructions.md"

# LangChain: the graph reads knowledge/ and skills/ next to it at import.
rm -rf "$here/langchain/knowledge" "$here/langchain/skills"
mkdir -p "$here/langchain/knowledge" "$here/langchain/skills"
cp "$shared"/knowledge/*.md "$here/langchain/knowledge/"
cp "$here/instructions.md" "$here/langchain/instructions.md"

for src in "$shared"/skills/*.md; do
  name="$(basename "$src")"
  skill_with_frontmatter "$src" > "$here/stream/agent/skills/$name"
  skill_with_frontmatter "$src" > "$here/eve/agent/skills/$name"
  skill_with_frontmatter "$src" > "$here/langchain/skills/$name"
done

echo "prepared stream, eve and langchain from $shared"
