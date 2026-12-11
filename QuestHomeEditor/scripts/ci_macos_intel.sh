#!/usr/bin/env bash
set -euo pipefail

# Run the complete Intel toolchain, PhysX build, and tests under Rosetta.
if ! /usr/bin/arch -x86_64 /usr/bin/true 2>/dev/null; then
  sudo /usr/sbin/softwareupdate --install-rosetta --agree-to-license
fi
if [ ! -x /usr/local/bin/brew ]; then
  curl --fail --silent --show-error --location \
    https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh \
    --output /tmp/qhe-install-homebrew-intel.sh
  NONINTERACTIVE=1 /usr/bin/arch -x86_64 /bin/bash /tmp/qhe-install-homebrew-intel.sh
fi
export PATH=/usr/local/bin:/usr/local/sbin:/usr/bin:/bin:/usr/sbin:/sbin
/usr/bin/arch -x86_64 /bin/bash -c 'brew install cmake ninja molten-vk'
exec /usr/bin/arch -x86_64 /bin/bash QuestHomeEditor/scripts/ci_unix.sh macos-x64
