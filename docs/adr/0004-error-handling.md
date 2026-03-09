# ADR 0004: Error Handling Strategy

## Status
Accepted

## Date
2026-03-09

## Context
Python uses exceptions for error handling. The smolagents library has a hierarchy:
- AgentError (base)
  - AgentParsingError
  - AgentExecutionError
    - AgentToolCallError
    - AgentToolExecutionError
  - AgentMaxStepsError
  - AgentGenerationError

CL has the condition/restart system which is more powerful.

## Decision
We use **CL conditions** that mirror the Python exception hierarchy:
- `agent-error` (condition, base)
  - `agent-parsing-error`
  - `agent-execution-error`
    - `agent-tool-call-error`
    - `agent-tool-execution-error`
  - `agent-max-steps-error`
  - `agent-generation-error`

In the initial port, we use `handler-case` (equivalent to Python try/except).
Future iterations can add `restart-case` for more sophisticated error recovery.

### Rationale
- Direct mapping from Python makes the port easy to understand
- CL conditions carry the same information (error message)
- The hierarchy enables the same catch patterns
  (e.g., catching `agent-execution-error` catches both tool call and tool execution errors)

## Future Work
- Add restarts for common recovery scenarios (e.g., retry with different parameters)
- Add `handler-bind` for non-local error handling
- Consider using condition slots for structured error data beyond just a message
