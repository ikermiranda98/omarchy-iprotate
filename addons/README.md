# Add-ons

Each folder in here is an add-on: ipRotate loads its `Addon.qml` when the bar
starts and shows its card in the panel, under the scheduled rotation. ipRotate
ships with none. Add-ons are separate projects with their own installer;
updating ipRotate keeps them and uninstalling it removes them.

An add-on only adds its own folder and never changes ipRotate's files.

`Addon.qml` is an object that stays loaded with the panel closed. Its
`property Component card` is what it shows in the panel, or `null`. The card is
given the panel's width.

While it is on, an add-on's card is orange, `#ff9e64`, used as the status card
uses its green: 9% for the background, 30% for the border and full for the icon.
