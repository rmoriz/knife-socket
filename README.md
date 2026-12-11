# knife-socket

Routes `knife`'s Chef API traffic through a unix domain socket instead of a
local TCP port. One SSH master connection holds a SOCKS5 listener on that
socket; every `knife` process connects to it, so parallel runs share a single
SSH connection and nothing is exposed on a port.

This replaces `knife-bastion`, which listened on `127.0.0.1:4443` (reachable by
every local user) and mutated process-global `TCPSocket` settings.

## How it works

- `ssh -f -n -N -M -S <dir>/ctl.sock -D <dir>/socks.sock ...` runs one master.
  `-M`/`-S` give us `ssh -O check` for liveness and `ssh -O exit` for a clean
  stop, so no PID guessing.
- `KnifeSocket::ChefHook` is prepended to `Chef::HTTP::BasicClient` (`#http_client_builder`),
  because that is what Chef's HTTP stack actually builds — `Chef::HTTP#http_client`
  returns a `BasicClient`, never a `Net::HTTP`. Every `Net::HTTP` client Chef
  constructs gets its own `timeouted_connect` that opens the unix socket and
  speaks SOCKS5. TLS, certificate verification and SNI stay Net::HTTP's job —
  the host name never changes.
- Starting is serialised with `flock`, so two `knife` runs that start at the
  same moment produce one master. Liveness is decided by an actual SOCKS
  greeting: after an ssh crash the socket file survives, and that file must not
  be mistaken for a working tunnel.

## Requirements

- Ruby >= 3.2, `chef` >= 18, `net-http` >= 0.9. The gem refuses to load its
  transport on an older net-http: `Net::HTTP#timeouted_connect` is the only
  socket seam, and on net-http < 0.9 (Ruby 3.1–3.4 bundle 0.2–0.6) the override
  would be dead code and traffic would silently bypass the bastion.
- OpenSSH >= 8. `ssh -D <path>` is implemented upstream (`parse_forward` sets
  `listen_port = PORT_STREAMLOCAL` for a path containing `/`) but not documented
  in `man ssh`; `test/integration/bastion_test.rb` covers it against a real
  bastion.
- macOS or Linux.

## Install

```ruby
# Gemfile
gem 'knife-socket', path: '/path/to/knife-socket'
```

```ruby
# .chef/knife.rb
knife[:bastion_host] = 'bastion.example'
knife[:bastion_user] = ENV['USER']
require 'knife-socket/activate'
```

The keys are the ones `knife-bastion` used, so only the `require` changes.
Drop `require 'knife-bastion/activate'` from the same file.

Optional:

```ruby
knife[:socket_dir]      = '~/.cache/knife-socket' # default
knife[:socket_timeout]  = 10                     # seconds to wait for the socket
knife[:ssh_options]     = ['-o', 'IdentityFile=~/.ssh/id_bastion']
```

## State on disk

All of it lives in one directory, owned by you:

```
~/.cache/knife-socket/      0700
  socks.sock                0600  SOCKS5 listener
  ctl.sock                  0600  ssh control socket
  tunnel.lock               0600  flock target
  target                    0600  "user@bastion" this directory belongs to
```

The `target` marker is what keeps two knife configs from sharing one
directory: `ssh -O check` does not compare the destination, so without it a
second bastion would silently reuse the first master.

The directory is forced to `0700` on every use, even if it already exists with
wider permissions, and the socket is `chmod 0600` after it appears.

## Commands

```sh
knife socket status   # paths, alive/not running (exit 1 when down)
knife socket start    # idempotent; reports whether it started or reused
knife socket stop     # ssh -O exit, removes socket and control socket
```

Normal `knife` usage needs none of them: the tunnel starts on first request.

## IPv6

IP literals are sent as SOCKS address types, not as domain names: IPv4 as
`ATYP 1`, IPv6 as `ATYP 4` (16 bytes), with brackets stripped if present.
Bracketed client addresses (`https://[::1]/`) are normalised before Net::HTTP
sees them, so SNI is skipped as RFC 6066 requires and `post_connection_check`
runs against the literal.

## Tests

```sh
bundle exec rake              # unit tests + rubocop, exactly what CI runs
bundle exec rake test         # unit tests only
bundle exec rubocop
rake test:integration         # needs KS_BASTION_HOST, KS_BASTION_USER and KS_TARGET_HOST
```

CI runs on both forges (`.forgejo/workflows/ci.yml`, `.github/workflows/ci.yml`)
and only the unit tests plus style checks; the integration test needs a
reachable bastion and stays manual.
