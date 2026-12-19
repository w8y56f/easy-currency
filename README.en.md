# Easy Currency

[简体中文](README.md) · English

Easy Currency is a menu bar currency converter for macOS 15 and later, built with SwiftUI and AppKit. Enter an amount in any currency card to update all other cards instantly.

## Using the app

Left-click or right-click the dollar icon in the menu bar to show or hide the panel. Drag a flag or currency name to reorder cards, then drop it at the teal line. Press Esc to cancel a drag. Right-click a card to remove it.

| Toolbar button | Action |
| --- | --- |
| Add | Search country names, common aliases, currency names or codes in English and Chinese. Try “美国”, “America” or “USD”. The default limit is 15 currencies. |
| Copy | Copy all results in display order, one per line, with a tab between the amount and currency, e.g. `33.508\tChinese Yuan(CNY)`. |
| Pin | Keep the panel visible when switching apps. |
| Floating Mode | Open an always-on-top window. Drag the header to move it. Leaving floating mode restores the previous pin setting. |
| More | Open settings, view About, check for updates or quit. |

Under **Settings → General**, choose the language, appearance, login behavior, decimal precision, thousands separator, currency labels and currency limit.

## Widgets

Launch Easy Currency once. Right-click the desktop, choose Edit Widgets and search for Easy Currency, or add it from Notification Center. Small shows up to four currencies, Medium shows up to ten in two columns, and Large adds names. If the active currency falls outside the visible list, it takes the last slot.

Click a row to convert one unit. By default, the app and widget share the currency list and active currency. Typing an amount in the app only affects the main panel. Click refresh to fetch rates or the bottom-right arrow to open the panel. Widgets can use cached rates while the app is closed. macOS schedules background refreshes.

Right-click and choose Edit Widget to use the app amount, set decimal places or hide the update time. Turn off Follow app currency to choose a starting currency and an independent profile number. Widgets with the same number and starting currency share a selection. Choose different numbers to keep them separate.

## Exchange rates and app updates

Rates use USD as the base and refresh every six hours. Click the refresh button to sync manually. Hover over the sync time to see the source dates. Amounts are converted locally, and the last successful sync remains available offline. [Frankfurter](https://frankfurter.dev/)

Use **Settings → About** to check for updates or toggle automatic checks. Sparkle 2.10.1 checks daily by default. [Release instructions in Chinese](docs/updates.md)

## Development

Sign the app and widget with the same Apple development team. Set DEVELOPMENT_TEAM in project.yml to your own team and regenerate the project. The shared container uses the team ID as a prefix.

Open `EasyCurrency.xcodeproj`, select the `EasyCurrency` scheme and run on My Mac. After editing `project.yml`, run `xcodegen generate` to regenerate the project. The About tab appends ` - dirty` to the Git revision when the build includes uncommitted changes.

Run the unit tests with

```sh
xcodebuild -scheme EasyCurrency -destination 'platform=macOS' test
```

Flat flags come from [flag-icons 7.3.2](https://github.com/lipis/flag-icons/tree/v7.3.2) under the [MIT license](EasyCurrency/Flags/flag-icons-LICENSE.txt).
