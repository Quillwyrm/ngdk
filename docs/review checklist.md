i want a harsh audit of this codebase against my prior art like obel, orpg, newt. and AGENTS.md. i want flagged:
- unclear names
- bad comments/overly verbose comments
- bad orginization/ordering of state/functionality
- awkward/bad formatting/patterns
- redundant aliasing/staging that wraps expressions that express themselves fine (within reason)
- unclear or vauge error strings, or strings that could be improved.
- any correctness theatre/infered guard type code
- memoized state that could be better as derived when needed
- places where odins features/apis/capabilities can be better utilized.
- numeric types that are not chosen with a decently grounded reasoning
- dynamic arrays that could be better served fixed
- things that are not minimal accidental complexity
- any other smell you know i care about.

A known failure path does not establish a requirement to compensate for it. Identify the circumstance, consequence and benefit before adding ownership or recovery responsibilities.
