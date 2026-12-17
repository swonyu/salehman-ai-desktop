# Salehman GE Flips

**[Get the standalone Mac app source](https://github.com/swonyu/ge-flips-desktop)** to use the price viewer and budget calculator without a game client. The instructions below cover the original Java plugin.

This source module adds a Grand Exchange side panel to RuneLite. It ranks items using quoted spreads, configurable tax assumptions, trading volume and price age. The budget planner estimates how many units fit a budget in game currency. Orders and trades stay manual. A quote cannot guarantee a fill or a profit.

## Test the calculations

Use a JDK that supports Java 11 source and a compatible local Gradle installation. Run `gradle test` in this directory. Gradle resolves RuneLite 1.13.10 and other build dependencies from the repositories in [build.gradle](build.gradle). The build pins the client version to keep the source and SDK compatible.

The tests use synthetic data for ranking, budget limits, price history, notification selection and the feed contact check. They require no game session, login or live prices. The project contains no client launcher, installer or Gradle wrapper.

## Optional price feed

The feed starts disabled. The host JVM must explicitly provide the system property `salehmange.publicIssuesUrl` with the HTTPS issues page of a public GitHub repository you maintain. Use the form `https://github.com/OWNER/REPOSITORY/issues` with both names replaced. The syntax check cannot establish ownership or whether the page is monitored. Verify the public page and the price service’s requirements before enabling access.

The plugin reads the setting when the price client is created. Restart the host after changing or removing it. The page identifies the caller in the User-Agent header. The plugin never fetches that page. Do not supply a private contact, token or signed URL.

With an accepted setting, Refresh requests community item metadata, prices and volumes. Expanding a row can request price history. Auto-refresh defaults to off. The chart and wiki links open only on a manual click. Favorites and sort preferences use the host’s normal plugin configuration. No account settings or saved lists are included.

The [original BSD 2-Clause notice](LICENSE) accompanies this source. This copy has no Plugin Hub submission or game-client validation.
