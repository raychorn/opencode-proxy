# Isolate Git FOrk from Accidental PR Issue

## Step 1: Add upstream and Block Direct Pushes

Run these commands to connect the upstream repository for fetching while blocking any accidental pushes to it:

```
git remote add upstream git@github.com:betri28/opencode-proxy.git
git fetch upstream
git remote set-url --push upstream no_push
```

(Verify with git remote -v. You should see origin using SSH for both fetch/push, and upstream showing git@github.com:betri28/opencode-proxy.git (fetch) and no_push (push).)

Your remotes are configured properly—origin handles both fetch and push via SSH to your fork, while upstream fetches from betri28/opencode-proxy and blocks pushes with no_push.
Now complete the remaining branch isolation and guardrail steps inside ~/Projects/opencode-proxy:

## Isolate master and Create main

Bind master to pull from upstream and set up main to pull and push strictly with origin:
```
git checkout master
git branch --set-upstream-to=upstream/master master
git config branch.master.pushRemote origin

git checkout -b main
git push -u origin main
git config branch.main.remote origin
git config branch.main.pushRemote origin
```


## Install the pre-push Hook Failsafe

Add the local hook so nothing can ever push main to betri28/opencode-proxy:

```
cat << 'EOF' > .git/hooks/pre-push
#!/bin/sh
remote="$1"
url="$2"

if [ "$remote" = "upstream" ] || echo "$url" | grep -q "betri28/opencode-proxy"; then
  while read local_ref local_sha remote_ref remote_sha; do
    if [ "$local_ref" = "refs/heads/main" ]; then
      echo "ERROR: Pushing 'main' to betri28/opencode-proxy is strictly blocked." >&2
      exit 1
    fi
  done
fi
exit 0
EOF

chmod +x .git/hooks/pre-push

```


## Block gh pr create on main in ~/.bashrc

Add the shell wrapper so gh pr create stops if run while on main:


Option C: Skip ~/.bashrc and Use gh Default Repo Setting

If you prefer not to wrap gh in ~/.bashrc at all, gh has a built-in per-repository setting stored locally in .git/config. Inside ~/Projects/opencode-proxy, run:
```
gh repo set-default raychorn/opencode-proxy
```

• How it behaves: Running gh pr create anywhere inside ~/Projects/opencode-proxy will default to targeting your own fork (raychorn/opencode-proxy) instead of betri28/opencode-proxy. To open an upstream PR, you must explicitly pass --repo betri28/opencode-proxy.

Option C is a clean, native choice. It avoids touching your shell profile (~/.bashrc) and stores the setting directly inside ~/Projects/opencode-proxy/.git/config.

How gh repo set-default Works Under the Hood

When you run gh repo set-default raychorn/opencode-proxy, the GitHub CLI writes a single metadata key into your local .git/config under [remote "origin"]:

```
ini
[remote "origin"]
    url = git@github.com:raychorn/opencode-proxy.git
    fetch = +refs/heads/*:refs/remotes/origin/*
    gh-resolved = base
```

(When a repo is a fork, gh normally prompts you on first run to choose between the upstream parent and your fork, then saves that choice as gh-resolved = base or gh-resolved = <owner>/<repo>.)
• Default target: Every gh pr, gh issue, or gh workflow command you (or an AI coding agent) run inside ~/Projects/opencode-proxy automatically targets raychorn/opencode-proxy.
• Zero upstream accidents: Running gh pr create from main or any branch will never touch betri28/opencode-proxy unless you explicitly pass --repo betri28/opencode-proxy.
• Checking or changing it later: Run gh repo set-default --view at any time to verify which repository gh is targeting in that folder.

## Evidence

1. Inspect Local Git Configuration

Confirm that upstream push is disabled, gh-resolved=base is set, and main vs. master tracking is isolated:
```
git config --local --list | grep -E "remote\.|branch\."
```
• Expected output: Shows remote.upstream.pushurl=no_push, remote.origin.gh-resolved=base, branch.main.remote=origin, branch.main.pushremote=origin, and branch.master.remote=upstream.

2. Verify Branch Upstream Mappings

Confirm which remote branches your local main and master branches point to:
```
git branch -vv
```
• Expected output: * main points to [origin/main] and master points to [upstream/master].

3. Verify the pre-push Hook Exists and Is Executable

Check permissions on .git/hooks/pre-push:
```
ls -la .git/hooks/pre-push
```
• Expected output: Permissions start with -rwxr-xr-x (executable).

4. Dry-Run Test the Push Guardrail

Simulate pushing main to upstream using --dry-run (which triggers the pre-push hook and checks the remote URL without sending anything over the network):
```
git push --dry-run upstream main
```
• Expected output: Immediate rejection from either your pre-push hook (ERROR: Pushing 'main' to betri28/opencode-proxy is strictly blocked.) or Git's no_push URL (fatal: 'no_push' does not appear to be a git repository).
