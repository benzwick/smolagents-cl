# ADR 0002: Package Structure

## Status
Accepted

## Date
2026-03-09

## Context
We need to decide how to organize CL packages to mirror the Python module structure.
Python uses modules within a package (smolagents.utils, smolagents.models, etc.).
CL has several options:
1. One monolithic package
2. Many small packages (one per file)
3. A hierarchy using package-local nicknames

## Decision
We use **separate packages per module** with a naming convention of
`smolagents/<module>`:
- `smolagents/utils`
- `smolagents/monitoring`
- `smolagents/models`
- `smolagents/memory`
- `smolagents/tools`
- `smolagents/default-tools`
- `smolagents/agents`

Plus a top-level `smolagents` package that re-exports key symbols.

### Rationale
- Mirrors Python module structure (smolagents.utils -> smolagents/utils)
- Prevents symbol clashes (e.g., both models and memory define "tool-call" types)
- Explicit exports make the public API clear
- Avoids the "one giant package" anti-pattern that makes it hard to understand
  what depends on what

## Consequences
- Cross-module references require package prefixes (e.g., `smolagents/models:chat-message`)
- Package definitions need to be maintained in sync with exports
- The `smolagents` umbrella package simplifies usage for downstream consumers
