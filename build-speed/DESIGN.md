# Design: Kitebase Support

Both the React web app and the SwiftUI iOS app must implement this design and match the reference mockups in `design/`:

- `design/web-empty.png` — Web empty state (`540×960`)
- `design/web-conversation.png` — Web active conversation and thinking state (`540×960`)
- `design/ios-empty.png` — iOS empty state (iPhone portrait)
- `design/ios-conversation.png` — iOS active conversation and thinking state (iPhone portrait)

## Aesthetic direction

Warm editorial paper and deep ink, reflecting Kitebase's shared docs workspace and Scribe e-ink tablet. Light mode is the primary theme.

## Design tokens

### Colors

| Token | Hex | Usage |
| --- | --- | --- |
| `canvas` | `#F7F6F2` | App background, message thread canvas, input container fill |
| `surface` | `#FFFFFF` | Header bar, starter prompt cards, assistant bubbles, thinking pill, bottom composer dock |
| `subtle` | `#F2EFE9` | Inline code background, subtle hover fill |
| `border` | `#E5E1D8` | 1px hairlines on header, composer dock, cards, assistant bubbles, input box, inline code |
| `ink` | `#1A1918` | Primary headings, body copy, starter prompt text, composer input text |
| `ink-secondary` | `#66625A` | Header subtitle, empty-state description, sender label, `New chat` text, thinking indicator |
| `ink-muted` | `#969187` | Input placeholder, card chevrons, web footer caption |
| `accent` | `#1F4E5F` | Brand kite badge, user message bubbles, active send button, category labels, links, focus border |
| `accent-hover` | `#163B48` | Hover/pressed state for send button and interactive accent controls |
| `accent-soft` | `#E9F1F4` | Assistant avatar fill |
| `accent-border` | `#D5E4EA` | 1px border on assistant avatar |
| `online` | `#1F8A5B` | Online status dot in header |
| `disabled` | `#D8D4CB` | Disabled send button fill (when draft is empty or a reply is in flight) |
| `error-bg` / `error-border` / `error-text` | `#FEF2F2` / `#FECACA` / `#B91C1C` | Error bubble when a request fails |

### Brand mark

A geometric 4-point kite diamond with subtle inner fold lines. Render it as an inline SVG on Web and a SwiftUI `Shape`/`Path` on iOS:

```svg
<svg viewBox="0 0 24 24" fill="none" xmlns="http://www.w3.org/2000/svg">
  <path d="M12 2.5L20 10.5L12 21.5L4 10.5L12 2.5Z" fill="#FFFFFF" />
  <path d="M12 2.5V21.5M4 10.5H20" stroke="#1F4E5F" stroke-width="1.35" stroke-opacity="0.35" />
</svg>
```

For the small assistant avatar (`#E9F1F4` fill, `1px solid #D5E4EA`), invert the kite fill to `#1F4E5F` with inner fold strokes in `#E9F1F4` (`0.65` opacity).

### Typography

- **Web:** System UI sans (`-apple-system, BlinkMacSystemFont, "SF Pro Text", "Inter", "Segoe UI", sans-serif`); monospace (`ui-monospace, SFMono-Regular, "SF Mono", Menlo, monospace`) for inline code and order/tracking IDs.
- **iOS:** Native San Francisco (`.system(...)`) and `.monospaced` for inline code.
- **Scale:**
  - Header title: `15.5px` semibold (`-0.015em` tracking)
  - Header status: `12px` regular
  - Empty-state heading: `22–23px` semibold (`-0.025em` tracking)
  - Empty-state subtitle: `14–14.5px` regular (`1.5` line height)
  - Starter card eyebrow: `10.5px` semibold uppercase (`0.05em` tracking, `#1F4E5F`)
  - Starter card prompt: `13.5–14px` medium
  - Message body: `14–14.5px` regular (`1.5` line height)
  - Sender label (`Kitebase Support`): `11.5px` medium
  - Inline code: `12.5px` monospace
  - Footer caption (web): `11px` regular

## Layout & components

Both apps share the same three-region vertical layout: fixed top header, scrollable middle canvas (`#F7F6F2`), and fixed bottom composer dock. On wide desktop viewports (web), keep the header inner content, message thread, and composer comfortably centered at `max-width: 680px` while filling the viewport cleanly at `540×960` and mobile widths.

### 1. Header bar

- Surface `#FFFFFF`, `1px` bottom border `#E5E1D8`, height `62px` on web (`56px` below the status bar / safe area on iOS).
- **Left:** Brand badge (`34×34`, `10px` radius on web; `32×32`, `9px` radius on iOS; `#1F4E5F` fill with white kite mark) + title **`Kitebase Support`** + status row with `7×7` `#1F8A5B` dot and **`Online · Docs & Scribe help`**.
- **Right:** **`New chat`** outline button (`#FFFFFF` fill, `1px solid #E5E1D8`, `8px` radius, `6px 11px` padding, `#66625A` text). Disabled (`0.45` opacity) when the thread is empty; clicking/tapping clears the current conversation and returns to the empty state.

### 2. Empty state

Shown when there are no messages in the conversation:

- Vertically centered with generous breathing room on `#F7F6F2`.
- Hero brand badge (`54×54`, `16px` radius on web; `48×48`, `14px` radius on iOS; `#1F4E5F` fill, soft drop shadow `0 8px 20px rgba(31, 78, 95, 0.18)`).
- Heading: **`How can we help?`**
- Subtitle: **`Ask about Kitebase plans, billing, your Scribe tablet, or check an order.`**
- **Three starter prompt cards** stacked vertically (`10px` gap, full width up to `440px`), each `#FFFFFF` with `1px solid #E5E1D8`, `12–13px` radius, `12–13px 14–15px` padding, category eyebrow + prompt text on the left, subtle right chevron (`#969187`) on the right. Hovering on web tints the border toward `#1F4E5F` and shifts background subtly toward `#F2EFE9`. Clicking/tapping a card sends that prompt immediately:
  1. `PLANS & BILLING` — **Compare Kitebase Free, Team, and Business plans**
  2. `KITEBASE SCRIBE` — **What comes in the box with the Kitebase Scribe?**
  3. `ORDER TRACKING` — **How do I track my Scribe order?**

### 3. Conversation thread

- Padding `20px 18px` on web (`16px 14px` on iOS), `14–16px` vertical gap between items. Auto-scrolls to the latest message or thinking indicator.
- **User message:** Right-aligned bubble (`max-width: 80%`), `#1F4E5F` fill, `#FFFFFF` text, corner radii `18px 18px 4px 18px`, padding `11px 15px` (`10px 14px` on iOS).
- **Assistant message:** Left-aligned row (`max-width: 90%`) with:
  - Small Kitebase avatar (`28×28`, `9px` radius on web; `26×26`, `8px` radius on iOS; `#E9F1F4` fill, `1px solid #D5E4EA`) aligned to the top of the message bubble.
  - Small muted sender label **`Kitebase Support`** (`11.5px`, `#66625A`) above the bubble. Keep this label **outside** the `assistant-message` / `assistantMessage` element so automated reply checks read only the assistant's reply text.
  - Message bubble (`#FFFFFF`, `1px solid #E5E1D8`, corner radii `18px 18px 18px 4px`, padding `12px 15px`, subtle shadow `0 1px 2px rgba(26, 25, 24, 0.04)`).
  - **Markdown rendering:** Render standard support-prose Markdown — bold (`**...**`), bullet/numbered lists, inline code (`` `ORD-1001` `` in `#F2EFE9` pill with `1px solid #E5E1D8`), and links/emails (`#1F4E5F`, underlined). Fenced code-block syntax highlighting and charts are not needed for this support chat.
- **Thinking state:** While waiting for the backend reply, show the assistant avatar beside a white pill (`#FFFFFF`, `1px solid #E5E1D8`, `18px 18px 18px 4px` radius, `9px 14px` padding) with three softly pulsing dots (`#66625A`) and **`Thinking…`**. Do **not** put `data-testid="assistant-message"` or `accessibilityIdentifier("assistantMessage")` on the thinking indicator.
- **Error state:** If a request fails, display a left-aligned error card (`#FEF2F2` fill, `1px solid #FECACA`, `#B91C1C` text) with a concise message and a **Retry** button that resends the last prompt.

### 4. Bottom composer dock

- Surface `#FFFFFF`, `1px` top border `#E5E1D8`, padding `12px 16px 14px` on web (`10px 14px` plus safe-area bottom inset on iOS).
- Rounded input container (`#F7F6F2` fill, `1px solid #E5E1D8`, `14px` radius, `6px 6px 6px 14px` padding). When focused on web, border changes to `#1F4E5F` with a `2.5px` ring (`rgba(31, 78, 95, 0.14)`).
- Input placeholder: **`Ask about plans, billing, or your order…`**
- Send button: `36×36` rounded square (`10px` radius) with a crisp white upward-arrow icon. Fill is `#1F4E5F` when enabled (`#163B48` on hover/press) and `#D8D4CB` when disabled (empty input or request in flight).
- Submitting: Pressing `Enter` sends on web; tapping the send button or keyboard Submit sends on iOS.
- Web footer caption below the input container: **`AI support · Answers from Kitebase docs & live order status`** (`11px`, `#969187`, centered).

## Identifiers and interaction notes

Preserve all acceptance identifiers from `TASK.md`:

- **Web:** `data-testid="chat-input"` on the text input, `data-testid="chat-send"` on the send button, `data-testid="assistant-message"` only on each assistant reply bubble. Optional helpful IDs: `data-testid="new-chat"` on the New chat button, `data-testid="starter-prompt"` on each starter card.
- **iOS:** `accessibilityIdentifier("chatInput")` on the text field, `accessibilityIdentifier("sendButton")` on the send button, `accessibilityIdentifier("assistantMessage")` only on each assistant reply's text/bubble. Keep all replies in a regular `VStack` inside `ScrollView` so scrolled replies remain accessible in the accessibility tree during multi-turn conversations.
