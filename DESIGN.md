# Talku — Design System (`DESIGN.md`)

## Philosophy: Human Restraint (90% Neutral / 10% Emerald)
Talku follows native mobile messaging restraint (Signal, Messenger, Apple HIG):
- **90% neutral surfaces**: Pure paper white (`#FFFFFF` / `#F2F4F6`) in Light Mode and true carbon graphite (`#0E1012` / `#14171A` / `#1C2024`) in Dark Mode — never tinted dark-green backgrounds.
- **Unboxed mobile screens**: Auth and Add Friend render directly on the canvas without floating SaaS card wrappers, radial glow blobs, prefix icons inside inputs, or marketing lock/shield slogans.
- **Matte avatars**: Low-saturation flat fills with crisp initials and an optional online presence dot — no candy 2-stop gradients or neon story rings.
- **Borderless conversation UI**: Divider-free inbox rows with a subtle `9px` unread emerald dot; borderless chat bubbles clustered by sender (`3px` inner gap, `20px`/`5px` adaptive corners, end-of-cluster timestamps).

## Brand Mark
- **Icon**: **Happy Wink Bubble** (`assets/icons/talku_icon.svg`) — rounded speech bubble with a winking right eye, shiny left eye, rosy cheeks (`#FF8FA3`), and a gentle smile.

## Color Palette

### Brand & Semantic Tokens
| Token | Hex | Usage |
| :--- | :--- | :--- |
| `deepEmerald` | `#008F4C` | Outgoing chat bubbles (white text), primary Light CTA, call accept |
| `signalMint` | `#00B862` | Online presence dot, Dark Mode primary accent |
| `pineCharcoal` | `#111315` | Primary ink in Light Mode |
| `sageSlate` | `#6E747C` | Secondary ink, timestamps, hints in Light Mode |
| `coralRed` | `#E04646` | End call, decline, missed call, destructive actions |
| `warmAmber` | `#D9901A` | Reconnecting / weak network warning |
| `blushPink` | `#FF8FA3` | Brand icon cheek accent |

### Light Mode Surfaces (Pure Paper)
| Token | Hex | Usage |
| :--- | :--- | :--- |
| `lightCanvas` | `#FFFFFF` | Scaffold & AppBar background |
| `lightSubtleSurface` | `#F2F4F6` | Inputs, incoming chat bubbles, grouped settings lists |
| `lightBorder` | `#E7EAEE` | Hairline separators where required |
| `lightOutgoingBubble` | `#008F4C` | Outgoing chat bubble (with `#FFFFFF` text) |

### Dark Mode Surfaces (True Carbon)
| Token | Hex | Usage |
| :--- | :--- | :--- |
| `darkCanvas` | `#0E1012` | Scaffold background & active Call screen backdrop |
| `darkSurface` | `#14171A` | Dialogs & elevated modals |
| `darkSubtleSurface` | `#1C2024` | Inputs, incoming chat bubbles, grouped settings lists |
| `darkBorder` | `#252A30` | Hairline separators where required |
| `darkOutgoingBubble` | `#008F4C` | Outgoing chat bubble (with `#FFFFFF` text) |
| `darkPrimaryInk` | `#F3F4F6` | Primary text in Dark Mode |
| `darkMutedInk` | `#8C939D` | Timestamps & secondary text in Dark Mode |

## Layout & Typography
- **Minimum touch target**: `48x48 dp` on interactive controls.
- **Spacing scale**: `4, 8, 12, 16, 20, 24, 32`.
- **Corner radii**: Chat bubbles `20` (`5` on inner clustered corners), Inputs `12` (auth/connect) or `10` (inbox search) or `20` (chat composer), Grouped settings `14`.
- **Call Screen**: Uses `darkCanvas` (`#0E1012`) with centered partner identity/timer at top, matte avatar in center, and clean `58px` circular controls at bottom.
