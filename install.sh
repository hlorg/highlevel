#!/bin/sh
# Installs Highlevel on Linux or macOS: the prebuilt binary for this
# computer, from the latest release on GitHub or the one named, checked
# against its SHA-256 sum.
#
#   curl -fsSL https://raw.githubusercontent.com/hlorg/highlevel/main/install.sh | sh
#   curl -fsSL https://raw.githubusercontent.com/hlorg/highlevel/main/install.sh | sh -s -- --version v0.1.0 --dir /usr/local/bin
#
# Then, at a terminal, it goes on to what your first app needs: it asks
# which kind of app you will make (PHP, Go or Rust), shows which of its tools
# are here (PHP and Composer, Node.js, pnpm, the Laravel CLI, Go, Rust), and
# asks y/n before installing each one that is missing, with its own
# installer. `highlevel setup` is that step, and can be run again at any
# time. --no-setup leaves it out; --yes answers yes to each.
#
#   curl -fsSL https://raw.githubusercontent.com/hlorg/highlevel/main/install.sh | sh -s -- --stack go
#   curl -fsSL https://raw.githubusercontent.com/hlorg/highlevel/main/install.sh | sh -s -- --no-setup
#
# On Windows, use install.ps1 in PowerShell, or this script under WSL.

set -eu

usage() {
    cat <<'EOF'
Installs Highlevel: the prebuilt binary for this computer, checked against its SHA-256 sum.
Then, at a terminal, it asks which kind of app you will make, and asks y/n before installing
each tool that kind needs and this computer lacks: PHP and Composer, Node.js, pnpm, the
Laravel CLI, Go, Rust. Nothing but Highlevel is installed without a yes.

Options (or the environment variable beside each):
  --version <tag>   HIGHLEVEL_VERSION       the release to install, such as v0.1.0 (default: the latest)
  --dir <folder>    HIGHLEVEL_INSTALL_DIR   where to put `highlevel` (default: ~/.local/bin)
  --stack <kind>    HIGHLEVEL_STACK         the kind of app to set up for: php, go or rust (default: it asks)
  --agent <agent>   HIGHLEVEL_AGENT         a coding agent to install too: claude, opencode, grok or none
  -y, --yes         HIGHLEVEL_SETUP=yes     install what the stack needs without asking (PHP's, unless --stack)
  --no-setup        HIGHLEVEL_SETUP=no      install Highlevel alone
  -h, --help        this help
EOF
}

say() {
    printf '%s\n' "$*"
}

# Weight and a little colour at a terminal that shows them; none in a pipe or a log.
bold=
dim=
green=
cyan=
red=
plain=
done_mark=
if [ -t 1 ] && [ -z "${NO_COLOR:-}" ] && [ "${TERM:-dumb}" != dumb ]; then
    escape=$(printf '\033')
    bold="${escape}[1m"
    dim="${escape}[2m"
    green="${escape}[32m"
    cyan="${escape}[36m"
    plain="${escape}[0m"
    done_mark="${green}✓${plain} "
fi
if [ -t 2 ] && [ -z "${NO_COLOR:-}" ] && [ "${TERM:-dumb}" != dumb ]; then
    red="$(printf '\033')[1;31m"
fi

fail() {
    if [ -n "$red" ]; then
        printf '%serror%s: %s\n' "$red" "$(printf '\033')[0m" "$*" >&2
    else
        printf 'error: %s\n' "$*" >&2
    fi
    exit 1
}

has() {
    command -v "$1" > /dev/null 2>&1
}

# Fetches a URL into a file. Over HTTPS, a redirect may not leave HTTPS.
fetch() {
    if has curl; then
        case $1 in
            https://*) curl -fsSL --proto '=https' --tlsv1.2 -o "$2" "$1" ;;
            *) curl -fsSL -o "$2" "$1" ;;
        esac
    else
        wget -q -O "$2" "$1"
    fi
}

# The tag of the latest release, from where its page redirects to.
latest() {
    if has curl; then
        url=$(curl -fsSLI -o /dev/null -w '%{url_effective}' "$1/latest") || return 1
    else
        url=$(wget -q -S -O /dev/null "$1/latest" 2>&1 | sed -n 's/^ *[Ll]ocation: *//p' | tail -n 1 | tr -d '\r') || return 1
    fi
    tag=${url##*/}
    case $tag in
        v[0-9]*) say "$tag" ;;
        *) return 1 ;;
    esac
}

# The release's name for this computer: architecture, then system.
target() {
    os=$(uname -s)
    arch=$(uname -m)
    case $os in
        Linux)
            system=unknown-linux-musl
            ;;
        Darwin)
            system=apple-darwin
            # A shell under Rosetta says x86_64 on Apple silicon: take the native binary.
            if [ "$arch" = x86_64 ] && [ "$(sysctl -n sysctl.proc_translated 2> /dev/null || true)" = 1 ]; then
                arch=arm64
            fi
            ;;
        MINGW* | MSYS* | CYGWIN* | Windows_NT)
            fail "on Windows, install Highlevel from PowerShell: irm https://raw.githubusercontent.com/hlorg/highlevel/main/install.ps1 | iex"
            ;;
        *)
            fail "there is no Highlevel binary for $os. Build it from its source, as https://github.com/hlorg/highlevel#install says."
            ;;
    esac
    case $arch in
        x86_64 | amd64) arch=x86_64 ;;
        aarch64 | arm64) arch=aarch64 ;;
        *) fail "there is no Highlevel binary for $arch on $os. Build it from its source, as https://github.com/hlorg/highlevel#install says." ;;
    esac
    say "$arch-$system"
}

sha256() {
    if has sha256sum; then
        sha256sum "$1" | cut -d ' ' -f 1
    elif has shasum; then
        shasum -a 256 "$1" | cut -d ' ' -f 1
    elif has openssl; then
        openssl dgst -sha256 -r "$1" | cut -d ' ' -f 1
    else
        fail "sha256sum, shasum or openssl is needed to check the download. Nothing was installed."
    fi
}

# Whether there is a terminal to ask at. Piped into sh, this script's own
# input is the script, so the questions are asked at the terminal itself.
at_terminal() {
    [ -z "${CI:-}" ] && [ -t 1 ] && (: < /dev/tty) 2> /dev/null
}

# What your first app needs, after Highlevel itself: `highlevel setup` shows
# which tools are here and installs the ones that are missing, asking y/n
# before each. Sets `setup` to what it did: asked, yes, failed, or nothing.
prerequisites() {
    setup=
    [ "$mode" != no ] || return 0
    # A release before 0.3.0 has no `highlevel setup`: its console's Setup installs the tools.
    "$dir/highlevel" setup --help > /dev/null 2>&1 || return 0
    set --
    [ -z "$stack" ] || set -- "$@" --stack "$stack"
    [ -z "$agent" ] || set -- "$@" --agent "$agent"
    if [ "$mode" = yes ]; then
        say ""
        if "$dir/highlevel" setup --yes "$@"; then
            setup=yes
        else
            setup=failed
        fi
    elif at_terminal; then
        say ""
        # Ctrl-C ends the questions, not this script: what was installed stays, and the lines after still say what is next.
        trap : INT
        "$dir/highlevel" setup "$@" < /dev/tty || true
        trap 'exit 130' INT TERM
        setup=asked
    fi
}

main() {
    releases=${HIGHLEVEL_RELEASES:-https://github.com/hlorg/highlevel/releases}
    version=${HIGHLEVEL_VERSION:-}
    dir=${HIGHLEVEL_INSTALL_DIR:-}
    stack=${HIGHLEVEL_STACK:-}
    agent=${HIGHLEVEL_AGENT:-}
    mode=${HIGHLEVEL_SETUP:-ask}
    alone=

    while [ $# -gt 0 ]; do
        case $1 in
            --version)
                [ $# -ge 2 ] || fail "--version takes a release, such as v0.1.0."
                version=$2
                shift 2
                ;;
            --version=*)
                version=${1#*=}
                shift
                ;;
            --dir)
                [ $# -ge 2 ] || fail "--dir takes a folder."
                dir=$2
                shift 2
                ;;
            --dir=*)
                dir=${1#*=}
                shift
                ;;
            --stack)
                [ $# -ge 2 ] || fail "--stack takes a kind of app: php, go or rust."
                stack=$2
                shift 2
                ;;
            --stack=*)
                stack=${1#*=}
                shift
                ;;
            --agent)
                [ $# -ge 2 ] || fail "--agent takes an agent: claude, opencode, grok or none."
                agent=$2
                shift 2
                ;;
            --agent=*)
                agent=${1#*=}
                shift
                ;;
            -y | --yes)
                mode=yes
                shift
                ;;
            --no-setup)
                alone=yes
                shift
                ;;
            -h | --help)
                usage
                exit 0
                ;;
            *)
                fail "$1 is not an option of this script. It takes --version <tag>, --dir <folder>, --stack <kind>, --agent <agent>, --yes and --no-setup."
                ;;
        esac
    done

    case $mode in
        ask | yes | no) ;;
        *) fail "HIGHLEVEL_SETUP is ask, yes or no, not $mode." ;;
    esac
    # --no-setup holds wherever it is given: beside it, --yes installs nothing more.
    [ -z "$alone" ] || mode=no
    case $stack in
        "" | php | go | rust) ;;
        *) fail "--stack is php, go or rust, not $stack." ;;
    esac
    case $agent in
        "" | claude | opencode | grok | none) ;;
        *) fail "--agent is claude, opencode, grok or none, not $agent." ;;
    esac
    if [ -z "$dir" ]; then
        [ -n "${HOME:-}" ] || fail "HOME is not set: choose a folder with --dir."
        dir=$HOME/.local/bin
    fi
    has curl || has wget || fail "curl or wget is needed to download Highlevel."
    has tar || fail "tar is needed to unpack Highlevel."

    target=$(target)
    mkdir -p "$dir" 2> /dev/null || fail "could not make $dir: choose another folder with --dir. Nothing was installed."
    [ -w "$dir" ] || fail "$dir cannot be written to: choose another folder with --dir, or run this as a user who can write there. Nothing was installed."
    if [ -z "$version" ]; then
        version=$(latest "$releases") || fail "found no release of Highlevel at $releases."
    fi
    case $version in
        v*) ;;
        *) version=v$version ;;
    esac

    name=highlevel-$version-$target
    download=$releases/download/$version
    tmp=$(mktemp -d 2> /dev/null || mktemp -d -t highlevel)
    trap 'rm -rf "$tmp"' EXIT
    trap 'exit 130' INT TERM

    say "${dim}Downloading Highlevel $version for $target.${plain}"
    fetch "$download/$name.tar.gz" "$tmp/$name.tar.gz" ||
        fail "could not download $download/$name.tar.gz. Is $version a release of Highlevel? They are listed at $releases."
    fetch "$download/$name.tar.gz.sha256" "$tmp/$name.tar.gz.sha256" ||
        fail "could not download the SHA-256 sum, $download/$name.tar.gz.sha256. Nothing was installed."

    expected=$(cut -d ' ' -f 1 < "$tmp/$name.tar.gz.sha256")
    actual=$(sha256 "$tmp/$name.tar.gz")
    if [ -z "$expected" ] || [ "$actual" != "$expected" ]; then
        fail "the download does not match its SHA-256 sum (expected ${expected:-nothing}, got $actual). Nothing was installed."
    fi

    tar -xzf "$tmp/$name.tar.gz" -C "$tmp" || fail "could not unpack $name.tar.gz. Nothing was installed."
    [ -f "$tmp/$name/highlevel" ] || fail "$name.tar.gz holds no highlevel binary. Nothing was installed."

    before=
    if [ -x "$dir/highlevel" ]; then
        before=$("$dir/highlevel" --version 2> /dev/null || true)
    fi
    # Put in place in one step, so that a highlevel running from there is not cut short.
    cp "$tmp/$name/highlevel" "$dir/.highlevel.new"
    chmod 755 "$dir/.highlevel.new"
    mv -f "$dir/.highlevel.new" "$dir/highlevel"

    installed=$("$dir/highlevel" --version 2> /dev/null) || fail "$dir/highlevel was installed but does not run on this computer."
    if [ -n "$before" ] && [ "$before" != "$installed" ]; then
        say "${done_mark}Installed ${bold}$installed${plain} in $dir, in place of $before."
    else
        say "${done_mark}Installed ${bold}$installed${plain} in $dir."
    fi

    prerequisites

    case ":${PATH:-}:" in
        *":$dir:"*)
            case $setup in
                # `highlevel setup` has said what is next.
                asked | yes) ;;
                failed) ;;
                *)
                    say "${bold}Next:${plain} ${cyan}highlevel dev${plain}    (opens the console in your browser, to set up your stack and make your first project)"
                    say "${bold}Or:${plain} ${cyan}highlevel setup${plain}    (installs what your stack needs from the terminal, asking before each)"
                    ;;
            esac
            ;;
        *)
            say ""
            say "$dir is not on your PATH yet. Add this line to your shell's startup file (~/.profile, ~/.bashrc or ~/.zshrc), then open a new terminal:"
            say ""
            say "  ${cyan}export PATH=\"$dir:\$PATH\"${plain}"
            say ""
            case $setup in
                asked | yes | failed) say "${bold}Then:${plain} ${cyan}highlevel dev${plain}" ;;
                *) say "${bold}Then:${plain} ${cyan}highlevel dev${plain}, or ${cyan}highlevel setup${plain} to install what your stack needs from the terminal" ;;
            esac
            ;;
    esac
    # Asked to install without asking, and something is still missing: say so to what ran this.
    [ "$setup" != failed ] || exit 1
}

# Everything runs from here, so that a download cut short runs nothing.
main "$@"
