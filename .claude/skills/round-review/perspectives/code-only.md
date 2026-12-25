# Perspective: code only

Read the code as if there were no comments and no documents, and work out what it does.

- State the behaviour from the code alone. Then compare it with the names and comments.
- Follow each error path to its end. Is a failure reported as success, or swallowed?
- Follow each value from outside to where it is used. What if it is missing, of another type, or hostile?
- Would the tests fail if the changed condition were reversed? Name one change that no test would notice.
- What is left behind after a crash at each step that writes?
