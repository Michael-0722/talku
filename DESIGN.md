# Talku — Design System (`DESIGN.md`)

## Brand Mark
- **Icon**: **Happy Wink Bubble** (`assets/icons/talku_icon.svg`) — a Signal Mint (`#00C46A`) rounded speech bubble with a winking right eye, shiny left eye, rosy coral-pink cheeks (`#FF8FA3`), and a gentle smile in Pine Charcoal (`#0D2621`).
- **Wordmark**: `Talk` (`#0D2621` light / `#EEF6F3` dark) + `u` (`#00C46A`).

## Color Palette

### Brand & Semantic Tokens
| Token | Hex | Usage |
| :--- | :--- | :--- |
| `signalMint` | `#00C46A` | Primary CTA buttons, online indicator, active call accent, speech bubble |
| `deepEmerald` | `#008A4B` | Accessible green text/icons on light surfaces (WCAG AA) |
| `pineCharcoal` | `#0D2621` | Primary ink in Light Mode |
| `sageSlate` | `#5A706A` | Secondary ink, timestamps, hints in Light Mode |
| `coralRed` | `#E5484D` | End call, decline, missed call, destructive actions |
| `warmAmber` | `#F5A623` | Reconnecting / weak network warning |
| `blushPink` | `#FF8FA3` | Brand icon cheek accent |

### Light Mode Surfaces
| Token | Hex | Usage |
| :--- | :--- | :--- |
| `lightCanvas` | `#F7FAF8` | Scaffold background |
| `lightSurface` | `#FFFFFF` | App bar, composer, cards, incoming bubble |
| `lightBorder` | `#E4ECE8` | Dividers, bubble borders, input borders |
| `lightOutgoingBubble` | `#DCFCEB` | Outgoing chat bubble (with `#0D2621` text) |

### Dark Mode Surfaces (Midnight Pine)
| Token | Hex | Usage |
| :--- | :--- | :--- |
| `darkCanvas` | `#081412` | Scaffold background & active Call screen backdrop |
| `darkSurface` | `#10221E` | App bar, composer, cards, call control dock |
| `darkBorder` | `#1E3832` | Dividers, borders |
| `darkIncomingBubble` | `#162C27` | Incoming chat bubble (with `#EEF6F3` text) |
| `darkOutgoingBubble` | `#0E4D37` | Outgoing chat bubble (with `#F2FBF7` text) |
| `darkPrimaryInk` | `#EEF6F3` | Primary text in Dark Mode |
| `darkMutedInk` | `#8BA69E` | Timestamps & secondary text in Dark Mode |

## Layout & Typography
- **Minimum touch target**: `48x48 dp` on all interactive buttons (especially call controls and composer actions).
- **Spacing scale**: `4, 8, 12, 16, 20, 24, 32`.
- **Corner radii**: Bubbles `18` (with `4` on the tail corner), Cards `16`, Inputs/Pills `24`.
- **Call Screen**: Always uses `darkCanvas` (`#081412`) regardless of system theme so video feeds and controls stay high-contrast.
