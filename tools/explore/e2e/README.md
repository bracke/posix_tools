# Explore terminal tests

Build Explore in the parent crate first. From this directory run `alr build`
and `./bin/explore_e2e`. Build both mains together so the PTY can start
`bin/e2e_launcher`.

The Ada launcher claims one binary request by atomic rename in a private
run directory. It sets the session environment and calls Explore directly.
The request holds the session root, temporary directory, configuration
file and starting directory as separate strings. No shell parses the paths.

The suite covers concurrent claims, failed launch recovery, interrupts,
file creation, and private preview directory permissions.
