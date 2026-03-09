# ADR 0006: Testing Strategy

## Status
Accepted

## Date
2026-03-09

## Context
Python smolagents uses pytest with fixtures and markers. We need a CL testing
framework that supports TDD workflow.

## Decision
We use **FiveAM** as the testing framework.

### Test Organization
- One test file per source module (mirrors Python's test_*.py files)
- Test suites correspond to Python test classes
- Test names are descriptive and match the Python test names where possible

### Test Structure
```
cl/tests/
  package.lisp       - Test package definition
  test-utils.lisp    - Tests for utils module
  test-monitoring.lisp - Tests for monitoring module
  test-models.lisp   - Tests for models module
  test-memory.lisp   - Tests for memory module
  test-tools.lisp    - Tests for tools module
  test-agents.lisp   - Tests for agents module
```

### Running Tests
- `(asdf:test-system "smolagents")` - runs all tests
- `(fiveam:run! 'smolagents-tests:smolagents-tests)` - runs all tests
- Individual test suites can be run separately

## Consequences
- FiveAM is a well-established CL testing framework
- Test structure mirrors Python for easy comparison
- CI workflow can run tests via SBCL command line
