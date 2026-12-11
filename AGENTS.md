# AGENTS.md

Notes for anyone (human or agent) working on this gem.

## What this is

`knife-socket` replaces `knife-bastion`. One SSH master keeps a SOCKS5 listener
on a **unix domain socket**, and every `Net::HTTP` client Chef builds opens its
connection through it. No TCP port, no process-global `TCPSocket` state.

```
Chef::HTTP::BasicClient#http_client_builder  ->  subclass of Net::HTTP
  #initialize        attaches the transport
  #timeouted_connect opens the unix socket, speaks SOCKS5, returns it
Net::HTTP#connect    does TLS, SNI, verification as usual
```

## Commands

```sh
bundle install
bundle exec rake              # unit tests + rubocop (what CI runs)
bundle exec rake test         # unit tests only
bundle exec rubocop -a        # safe autocorrections
KS_BASTION_HOST=bastion.example KS_TARGET_HOST=chef.example KS_BASTION_USER=$USER bundle exec rake test:integration
```

`test:integration` talks to a real bastion and is never part of `rake` or CI.

## Layout

| Path | Responsibility |
|---|---|
| `lib/knife-socket/settings.rb` | knife config → paths, `0700` directory, `target` marker |
| `lib/knife-socket/socks5.rb` | SOCKS5 handshake on a unix socket, IPv4/IPv6/domain targets |
| `lib/knife-socket/runner.rb` | the only place that shells out to `ssh` |
| `lib/knife-socket/tunnel.rb` | lifecycle: flock, stale sockets, liveness probe |
| `lib/knife-socket/transport.rb` | attaches `timeouted_connect` to a `Net::HTTP` |
| `lib/knife-socket/chef_hook.rb` | prepends `Chef::HTTP::BasicClient` |
| `lib/chef/knife/socket_*.rb` | `knife socket start|status|stop` |

## Invariants (do not "simplify" these away)

- **The hook target is `Chef::HTTP::BasicClient`, not `Chef::HTTP`.** `Chef::HTTP#http_client`
  returns a `BasicClient`, never a `Net::HTTP`; hooking there raises `NoMethodError`
  on the first real request. Attaching happens inside the builder subclass's
  `initialize` because `build_http_client` calls `start` itself when keepalives
  are on.
- **`Net::HTTP#timeouted_connect` is the only seam, and it starts at net-http 0.9.**
  `Transport.ensure_seam!` refuses to run without it. Without the guard the
  override is dead code on older net-http and traffic silently bypasses the
  bastion — a silent security downgrade, not a cosmetic one.
- **`setsockopt` is neutralised on the socket.** `Net::HTTP#connect` sets
  TCP_NODELAY unconditionally, which raises `Errno::EOPNOTSUPP` on `AF_UNIX`.
  The socket must stay a real IO so OpenSSL can wrap it — a `SimpleDelegator`
  does not work there.
- **The tunnel lock must not reach the spawned process.** A `fork` inside the
  `flock` inherits and holds the lock forever. The real `ssh` is spawned via
  `Open3` (fds closed); the test double spawns a separate ruby process for the
  same reason.
- **Liveness is a SOCKS greeting, not a file.** After an ssh crash the socket
  file stays behind. `Tunnel#probe!` is the truth; a master that answers
  `ssh -O check` but not the probe is stopped, never unlinked under.
- **One directory belongs to one bastion.** The `target` marker
  (`user@host`, mode 0600) is compared on every start; `ssh -O check` does not
  compare destinations, so without it a second config reuses the first master.
- **Permissions:** directory `0700`, socket and control socket `0600`. Symlinked
  or foreign-owned directories are refused instead of re-permissioned.
- **IPv6:** literals go as SOCKS `ATYP 1`/`ATYP 4` (16 bytes), brackets stripped;
  a bracketed client address (`https://[::1]/`) is normalised before Net::HTTP
  sees it so SNI stays off and `post_connection_check` runs against the literal.

## Tests

Minitest 6 with plain doubles — `minitest/mock` was extracted to the separate
`minitest-mock` gem and is deliberately not a dependency here.

- `settings_test` — paths, `sun_path` limit, permissions, symlink refusal
- `socks5_test` — greeting, domain/IPv4/IPv6 targets, errors, timeouts, fd leak
- `transport_test` / `transport_ipv6_test` — TLS verification, SNI, brackets,
  the net-http seam guard
- `tunnel_test` — flock, concurrent start, stale sockets, half-dead master,
  foreign directory, permissions
- `chef_hook_test` — drives a **real** `Chef::HTTP::BasicClient`; a double that
  returns a `Net::HTTP` would pass while real knife crashes
- `runner_test` — the ssh command line (timeouts, `-D` path, destination last)

A test that cannot fail is worse than no test: assert observable behaviour
(request code, socket state, recorded calls), not that a method was defined.

## CI

Both workflows run `bundle exec rake` (tests + rubocop).

- `.forgejo/workflows/ci.yml` — `runs-on: docker` on the homelab runner
  (label `docker`, job container `ruby:3.4`). Actions must be referenced by
  absolute URL: the instance's `DEFAULT_ACTIONS_URL` points at itself, so a bare
  `actions/checkout@v4` would look for the action on the instance. If the
  runner ever drops job-container support, install Ruby inside the default
  `node:22-bookworm` image instead of switching labels.
- `.github/workflows/ci.yml` — Ruby 3.1/3.4/4.0 matrix via `ruby/setup-ruby`.

## Housekeeping

- Comments and docs in English, code in the style the files already use.
- Version lives in `lib/knife-socket/version.rb`; `spec.files` is a glob, so new
  files under `lib/` need no gemspec edit.
- Commit messages say *why* the change exists, not just what moved.
