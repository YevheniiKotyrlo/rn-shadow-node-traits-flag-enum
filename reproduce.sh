#!/usr/bin/env bash
# Runs clang-tidy (trunk) with clang-analyzer-optin.core.EnumCastOutOfRange, on Compiler Explorer,
# over react-native main's ReactCommon/react/renderer/core/ShadowNodeTraits.h and a function that sets
# two traits, as ConcreteViewShadowNode::BaseTraits does; then over the same header with
# `enum [[clang::flag_enum]] Trait`, which the check's documentation asks of a flag enum.
# Exit 1 while the header as it stands gets the finding and the annotated one does not,
# 0 once the header as it stands gets none, 2 when a step fails or the runs disagree another way.
set -uo pipefail
api=https://godbolt.org/api/compiler/clang_trunk/compile
header=packages/react-native/ReactCommon/react/renderer/core/ShadowNodeTraits.h

commit="$(curl -sS --fail --max-time 60 https://api.github.com/repos/react/react-native/commits/main | jq -r .sha)"; status=$?
(( status == 0 )) && [[ "${commit}" =~ ^[0-9a-f]{40}$ ]] || { echo "could not read react-native main's head"; exit 2; }
echo "react-native main: ${commit}"
source="$(curl -sS --fail --max-time 60 "https://raw.githubusercontent.com/react/react-native/${commit}/${header}")"; status=$?
(( status == 0 )) || { echo "could not fetch ${header}"; exit 2; }
grep -q '^  enum Trait : int32_t {$' <<< "${source}" || { echo "ShadowNodeTraits.h no longer declares 'enum Trait : int32_t'"; exit 2; }
grep -n 'traits_ = ShadowNodeTraits::Trait(traits_ | trait);' <<< "${source}" | sed 's/^/ShadowNodeTraits.h:/'

usage='
auto viewTraits() -> facebook::react::ShadowNodeTraits {
  auto traits = facebook::react::ShadowNodeTraits{};
  traits.set(facebook::react::ShadowNodeTraits::Trait::ViewKind);
  traits.set(facebook::react::ShadowNodeTraits::Trait::FormsStackingContext);
  return traits;
}'
# The header includes the umbrella guard of React Native's include tree, which a single file has not.
as_is="$(grep -v '#include <react/cxxstableapi/UmbrellaGuard.h>' <<< "${source}")${usage}"
annotated="${as_is/enum Trait : int32_t \{/enum [[clang::flag_enum]] Trait : int32_t \{}"

# $1: the source; prints clang-tidy's warnings.
tidy() {
  local answer
  answer="$(jq -n --arg source "$1" \
    '{source: $source, options: {userArguments: "-std=c++20 -x c++", tools: [{id: "clangtidytrunk", args: "--checks=-*,clang-analyzer-optin.core.EnumCastOutOfRange"}], filters: {}}}' |
    curl -sS --fail --max-time 120 --retry 2 "${api}" -H 'Content-Type: application/json' -H 'Accept: application/json' -d @-)" || return 2
  jq -e '.tools[0].stdout' > /dev/null <<< "${answer}" || { echo "no clang-tidy output" >&2; return 2; }
  jq -r '.tools[0].stdout[].text | select(test("warning:"))' <<< "${answer}"
}

version="$(curl -sS --fail --max-time 120 "${api}" -H 'Content-Type: application/json' -H 'Accept: application/json' \
  -d '{"source":"int main() {}","options":{"userArguments":"--version"}}' | jq -r '[.stdout[]?.text, .stderr[]?.text] | map(select(test("clang version"))) | first // empty')"
[[ -n "${version}" ]] || { echo "no clang version printed"; exit 2; }
echo "${version}"

found="$(tidy "${as_is}")"; status=$?
(( status == 0 )) || exit 2
found_annotated="$(tidy "${annotated}")"; status=$?
(( status == 0 )) || exit 2
echo "as it stands: ${found:-no finding}"
echo "with [[clang::flag_enum]]: ${found_annotated:-no finding}"

if [[ -n "${found_annotated}" ]]; then
  echo "SUMMARY: the annotated header gets a finding too, so the run cannot tell"; exit 2
fi
if [[ "${found}" == *EnumCastOutOfRange* ]]; then
  echo "SUMMARY: setting two traits casts a value no Trait enumerator names; [[clang::flag_enum]] on Trait clears it; exit 1"; exit 1
fi
if [[ -z "${found}" ]]; then
  echo "SUMMARY: the header as it stands gets no finding; exit 0"; exit 0
fi
echo "SUMMARY: the header as it stands gets another finding, so the run cannot tell"; exit 2
