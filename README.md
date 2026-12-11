# rn-shadow-node-traits-flag-enum

`bash reproduce.sh` reads react-native's `main`, takes its `ReactCommon/react/renderer/core/ShadowNodeTraits.h`, adds a function that sets two traits as `ConcreteViewShadowNode::BaseTraits` does, and runs clang-tidy (trunk) with `clang-analyzer-optin.core.EnumCastOutOfRange` over it on Compiler Explorer, then over the same header with `enum [[clang::flag_enum]] Trait`.

It needs `bash`, `curl` and `jq`. It exits 1 while the header as it stands gets the finding and the annotated one does not, 0 once the header gets none, and 2 when a step fails.
