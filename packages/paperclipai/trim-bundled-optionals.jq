# Bundled dependencies ship a node_modules built on one platform, so their
# optionalDependencies name platform packages (other @esbuild/* builds,
# fsevents) that are not in the bundle. npm records them in the lockfile
# anyway and `npm ci` then fails with "Missing: <pkg>@ from lock file".
# Drop optional deps of bundled packages that have no lockfile entry.
(.packages | keys | map(capture("node_modules/(?<n>(@[^/]+/)?[^/]+)$").n) | unique) as $present
| .packages |= with_entries(
    if .value.inBundle and .value.optionalDependencies then
      .value.optionalDependencies |= with_entries(select(.key as $k | $present | index($k)))
    else . end)
