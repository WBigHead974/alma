#!/usr/bin/env bash
# Unsigned build only. The entry module has no external packages.
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
TOOLS=${HARMONY_TOOLS:-/mnt/data/HarmonyOS-SDK/6.1.0.818/command-line-tools}
export JAVA_HOME=${JAVA_HOME:-/mnt/data/HarmonyOS-SDK/jre17}
export DEVECO_SDK_HOME="$TOOLS/sdk" DEVECO_NODE_HOME="$TOOLS/tool/node"
export PATH="$JAVA_HOME/bin:$DEVECO_NODE_HOME/bin:$TOOLS/bin:$PATH"
for tool in "$TOOLS/bin/hvigorw" "$JAVA_HOME/bin/java" "$DEVECO_NODE_HOME/bin/node"; do
  [[ -x "$tool" ]] || { printf 'Not executable: %s (set HARMONY_TOOLS and JAVA_HOME)\n' "$tool" >&2; exit 1; }
done
node "$TOOLS/hvigor/hvigor/node_modules/typescript/bin/tsc" --strict --target es2020 \
  --module commonjs --outDir build/test entry/src/main/ets/model/*.ts
# The monorepo root defaults to ESM. Make our generated CommonJS files explicit.
for model in LocalChat AgentModels PairingLink RelayHealth RemoteState MessageBlocks; do
  mv "build/test/$model.js" "build/test/$model.cjs"
done
node --test tests/*.test.cjs
args=(--mode module -p product=default -p module=entry@default -p buildMode=debug --offline --no-daemon)
hap=entry/build/default/outputs/default/entry-default-unsigned.hap
"$TOOLS/bin/hvigorw" "${args[@]}" clean
[[ ! -e "$hap" ]] || { echo 'Previous build remained after clean' >&2; exit 1; }
"$TOOLS/bin/hvigorw" "${args[@]}" assembleHap
python3 scripts/check-hap.py "$hap"
