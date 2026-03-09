# ADR 0001: Use Common Lisp for the Port

## Status
Accepted

## Date
2026-03-09

## Context
The smolagents library is a Python library for building AI agents that think in code.
We need to port it to another language to explore different implementation approaches
and provide an alternative for the Common Lisp ecosystem.

## Decision
We chose Common Lisp as the target language for the following reasons:

1. **Macro system**: CL's macro system enables powerful abstractions for agent DSLs
2. **Condition system**: CL's condition/restart system is superior to Python's
   exception handling for building resilient agents that can recover from errors
3. **Interactive development**: SLIME/SLY provide excellent interactive development
   with live code modification, which is valuable for agent development
4. **Performance**: CL compilers (SBCL) produce fast native code
5. **Homoiconicity**: Code-as-data is natural in Lisp, which aligns well with
   agents that "think in code"

## Consequences
- The CL ecosystem has fewer HTTP/JSON/AI libraries than Python
- We'll need to find CL equivalents for Python dependencies
- Some Python patterns (decorators, type hints) need adaptation for CL idioms
- The port aims to maintain close structural correspondence with Python for
  maintainability, even where a more "Lispy" approach might be natural
