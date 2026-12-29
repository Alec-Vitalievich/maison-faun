set -e
S=/tmp/faun; mkdir -p $S/shots
cd $S/shots
for f in *.png; do [ -e "$f" ] && sips -Z 1100 -s format jpeg -s formatOptions 70 "$f" --out "${f%.png}.jpg" >/dev/null && rm "$f"; done || true
cp $S/*.log $S/*.json $S/shots/ 2>/dev/null || true
git init -q; git add -A
git -c user.name=ci -c user.email=ci@users.noreply.github.com commit -qm "Test output"
AUTH=$(git -C "$GITHUB_WORKSPACE" config --get-regexp '^http\..*extraheader' | head -1 | cut -d' ' -f2- || true)
[ -n "$AUTH" ] || AUTH=$(cat $(git -C "$GITHUB_WORKSPACE" config --get-regexp '^includeif' | head -1 | awk '{print $2}') | sed -n 's/.*extraheader = //p' | head -1)
git -c http.https://github.com/.extraheader="$AUTH" push -qf https://github.com/$GITHUB_REPOSITORY HEAD:refs/heads/claude/test-output
