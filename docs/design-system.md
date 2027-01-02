# MozEmpresas — Design System Contract

## Objective
Keep the interface visually coherent while functionality evolves. New features reuse the existing system instead of introducing a new visual language.

## Reference principles
Single-source foundations, reusable components, consistent spacing, typography hierarchy, grid alignment, predictable navigation and accessibility. These principles are consistent with established design-system and usability guidance.

## Foundations
- Brand: MozEmpresas green and dark neutral.
- Surfaces: white, soft neutral and dark brand surface.
- Borders: one neutral line scale.
- Radius: use --radius for cards/panels and --radius-sm for compact elements.
- Shadows: use --shadow-sm and --shadow-md; do not invent new global shadow scales.
- Spacing: 4px base with an 8px rhythm through --space-*.
- Content width: --content.
- Page gutter: --gutter.
- Interactive control baseline: --control-height.
- Keyboard focus: --focus-ring.

## Page architecture
Public pages: global header, shared container, clear H1, primary action/search, content sections, contextual discovery, global footer.
Authenticated pages: global header, stable Área empresarial navigation, consistent content width, page-specific workflows inside reusable panels/cards.
The sidebar is navigation, not page content. Its structure must remain stable between authenticated routes.

## UX rules
- One primary action per meaningful surface.
- Search/filter controls precede result content on discovery pages.
- Related actions remain visually secondary.
- Empty, loading, error and success states are explicit.
- Use Mozambican Portuguese consistently.
- Do not expose internal implementation terminology.
- Company permissions are role/permission based, never buyer/seller classification.
- Mobile is a responsive adaptation, not a compressed desktop layout.
- Reuse an existing component before creating a new one.

## Layout rules
- Align top-level content to the shared container/grid.
- Use proximity and spacing to communicate relationships.
- Do not repair structural inconsistency with one-off margins.
- Do not add arbitrary page-specific breakpoints without a content reason.
- Do not add global CSS overrides to repair a single page.

## Typography rules
- One clear H1 per page.
- Section titles follow the established hierarchy.
- Body copy prioritizes readability.
- Small text is reserved for metadata, labels and fine print.
- Do not introduce new font families without a product-level decision.

## Definition of done for future functionality
- Uses existing foundations.
- Defines desktop/tablet/mobile behaviour.
- Defines loading/empty/error/success states.
- Keeps keyboard focus visible.
- Does not alter unrelated routes.
- Does not add a competing global style.
- Makes the primary action and hierarchy immediately understandable.

## One definition per element (2026-12-31)
`app/styles/standards.css` is the only place that defines these elements. Page styles and CSS modules add layout, never another version of them.

| Element | Use | Rule |
|---|---|---|
| Page header (private area) | `<header className="dashboard-topbar">` with `dashboard-welcome`, `dashboard-kicker`, `h1`, `p`; side box `page-summary` | One per page. Only the company overview keeps the dark banner. |
| Buttons | `.btn`, `.btn.primary`, `.btn.danger` (or `Button` from the component library) | Height from `--control-height`: 36px, 38px on large monitors, 40px on phones and touch screens. No button without a class. |
| Fields | plain `input`, `select`, `textarea` inside `.field`, `.commerce-form-grid` or `.filter-bar` | Size, border and focus come from the element. 16px text on phones. |
| Labels above titles | `.eyebrow` (public), `.dashboard-kicker` (private) | 12px, uppercase, brand colour, no box. |
| Statuses | `.tag` or `.status-pill` with `data-tone="success|warning|danger"` | One pill shape; colour only carries meaning. |
| Tabs | `.commerce-nav` with `aria-current="page"` | Underlined, scroll sideways on phones. |
| Messages | `.notice` (add `role="alert"` for problems), `.account-success`, `.form-error` | |
| Indicators | `.metric-cards` with `span` (label), `strong` (number), `small` (note) and, when the card is a link, `b` (where it leads); `inset` inside a panel without padding | One card everywhere; two columns on phones. |
| Search and filters | `.filter-bar` (`inset` inside a panel without padding), buttons in `.filter-actions` | The button stays on the row of the fields. |
| A record of a list | `.record` with `.record-head`, `.record-links` and folded forms | State on the right; forms at full width. |
| Name and value lists | `.value-list` | |
| Colours | `--color-text`, `--color-text-muted`, `--color-brand`, `--color-border`, `--color-surface-soft`, `--color-surface-muted` and the status tokens | No new greys or greens. Text keeps a contrast of at least 4.5. |
| Many actions in a table row or page | `<details>` | Rows stay readable; forms open on demand. |

Codes stored in the database are shown through `codeLabel()` in `lib/ui/labels.ts`. Never print a status, role or type directly.

## Sizes that follow the screen (2027-01-02)
`app/styles/tokens.css` holds the only sizes of text, controls and spacing. Page styles use the tokens, never a fixed heading size or a button height.

| Token | Use | From phone to large monitor |
|---|---|---|
| `--text-display` | Home and advertising headline | 26px to 42px |
| `--text-title` | `h1` of public pages | 23px to 32px |
| `--text-page` | `h1` of private pages | 20px to 24px |
| `--text-section` | `h2` of public pages | 18px to 23px |
| `--text-card` | Card and panel titles | 15px to 17px |
| `--text-figure` | Numbers of indicators and prices | 18px to 22px |
| `--font-size-sm` | Body of private pages, buttons, fields | 14px on phones, 13px on laptops, 14px from 1680px |
| `--control-height` | Buttons and fields | 40px on touch, 36px on laptops, 38px from 1680px |
| `--panel-space`, `--section-space` | Inside panels; between public sections | fluid |

`app/styles/workspace.css` is the only file that positions the header navigation, the side navigation and the content column. The current page is underlined right below its name in the header.

## Stabilization decision
The global stylesheet is historically accumulated and contains multiple generations of page-specific rules. Stabilization therefore starts with centralized foundations instead of another wholesale visual redesign. Future visual changes must be surgical and tied to a specific component or page.

This establishes the visual contract so functional development can continue without treating each feature as a redesign.

## Navigation and forms of the private areas (2027-01-02)

- The business area and the administration share one side navigation: a line icon and a name per link
  (`components/nav-icon.tsx`), the links scroll and the account with **Sair** stays fixed below them (`components/account-foot.tsx`).
- The links come from `workspaceNavGroups` for the fixed bar and for the drawer, so both always show the same.
- The drawer opens below 1024px in both areas, has a single close button, closes with Esc and cannot be reached with Tab while closed.
- Files are chosen with `FileInput` (or `AttachmentInput`, which also limits the total size); never with a bare `type="file"`.
- Help under a field is a `<small>` inside the label: regular weight, one size. A table without rows says "Ainda sem registos.".
