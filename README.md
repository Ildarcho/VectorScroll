# VectorScroll

**Autoscroll for macOS** · [Русская инструкция](README.ru.md) · [MIT](LICENSE)

Press **Control + Option + S** or **mouse button 5** once to place a marker under the pointer. Move the pointer above or below the marker to scroll. The farther you move, the faster the page travels. Leave the pointer in place to keep scrolling at the same speed.

Move back to the center to pause. Press the trigger again to stop. A regular click or keystroke also stops scrolling and still reaches the active app.

## Build and try it

Version 1.6.1 requires macOS 14 or later and Apple Command Line Tools with Swift 6. The interface is in Russian. The build uses Apple frameworks and generates the icon locally.

From the project directory, run

```sh
./build.sh
open build/VectorScroll.app
```

Try the blue preview area in the settings window before granting any permissions. The expand button opens a larger preview. Press **Esc** to return to the settings.

For a permanent installation, select **Установить…** and choose your Applications folder. **Продолжить здесь** runs the current copy in place. The build is signed locally, so macOS can ask you to confirm access again after rebuilding.

## Scrolling in other apps

1. Choose **Запросить доступ…** to request permission to post input events. Review the system prompt before granting access. macOS grants broader capabilities than scrolling alone.
2. Return to VectorScroll and choose **Проверить**. A green indicator means the corresponding trigger is registered.
3. Point at a scrollable area and press your trigger. Events follow the pointer, even if it moves into another scrollable pane. Switching apps or desktops ends the session.

Close the window with **⌘W** to keep VectorScroll running in the menu bar. Use **⌘Q** to quit.

| Setting | Behavior |
| --- | --- |
| Trigger | Select mouse button 3, 4 or 5. Choose **Без мыши** for keyboard-only control. |
| Speed and acceleration | Adjust how quickly scrolling speeds up as you move away from the marker. |
| Dead zone | Set how far the pointer can move around the center without scrolling. |
| Direction | Enable horizontal scrolling or reverse either axis independently. |
| Marker | Set opacity between 10% and 100%. The default is 45%. |

## Privacy

The app registers a keyboard shortcut using Carbon. It uses event counts to detect when to stop without reading the text you type. If you enable a mouse trigger, the selected button is intercepted so the underlying app does not act on it. Keyboard-only mode skips the mouse event tap.

VectorScroll stores preferences locally. It has no network client, analytics or automatic updater. The sandboxed installer uses the destination you choose in the macOS save dialog. See [the entitlements](Resources/VectorScroll.entitlements) and [input handling](Sources/Input.swift).

## Tests

Run `./test.sh` in a graphical macOS session. You can also run each group separately.

| Command | Coverage |
| --- | --- |
| `./test.sh engine` | Direction, speed, dead zone and fractional movement |
| `./test.sh input` | Mouse triggers, coordinates and scroll wheel events |
| `./test.sh appkit` | Services menu and scrolling in an offscreen document |
| `./test.sh install` | Installation, backups, rollback and access checks |

The tests use local events and temporary files. They do not send input to other applications.
