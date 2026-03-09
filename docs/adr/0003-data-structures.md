# ADR 0003: Data Structure Choices

## Status
Accepted

## Date
2026-03-09

## Context
Python uses `@dataclass` extensively for structured data (TokenUsage, Timing,
ChatMessage, ActionStep, etc.). CL has several options:
1. `defstruct` - efficient, auto-generates constructors/accessors
2. `defclass` - flexible, supports inheritance and method dispatch
3. Plain alists/plists

## Decision
We use a **mixed approach**:

- **`defstruct`** for simple data containers (TokenUsage, Timing, ToolCall,
  ChatMessage, all MemoryStep subtypes, RateLimiter, Retrying). These correspond
  directly to Python `@dataclass` types and benefit from struct efficiency.

- **`defclass`** for protocol/abstract types that need method dispatch (Tool, Model,
  MultiStepAgent and its subclasses). These correspond to Python ABC classes.

- **Alists** for configuration data (prompt templates, tool definitions for LLM).
  These correspond to Python TypedDicts and JSON-like data.

### Rationale
- `defstruct` is more efficient (slot access is inlined) and auto-generates
  useful functions (make-X, X-p, copy-X, etc.)
- `defclass` is needed where we need generic function dispatch (tool-forward,
  model-call, step-agent)
- Alists are natural for JSON-like configuration that gets serialized/deserialized

## Consequences
- `defstruct` types can't use multiple inheritance (not needed for data types)
- `defstruct` types can't easily change slot definitions without recompiling
- `defclass` types may be slightly slower for slot access
- This mixed approach matches how experienced CL developers typically work
