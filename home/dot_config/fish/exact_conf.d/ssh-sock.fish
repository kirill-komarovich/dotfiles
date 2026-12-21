if test -n "$SSH_AUTH_SOCK"; and not test -S "$SSH_AUTH_SOCK"
    set -gx SSH_AUTH_SOCK (launchctl getenv SSH_AUTH_SOCK)
end
