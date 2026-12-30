# Coding-agent transcripts in blog posts

Use the `agent-message.html` include to place an authentic coding-agent message
inside a post or lab. By default, the body is displayed verbatim in a
monospaced, horizontally scrollable code area; pass `render_markdown="true"`
when an agent reply contains structured Markdown that should render as formatted
prose and syntax-highlighted code.

## What readers see

Each message is a quiet, rectangular panel with a narrow left accent and a small
role label. The label is generated visually, so copying the transcript body does
not copy the label.

```text
│ 🧙‍♂️ HUMAN                               muted blue-grey accent
│ Assess the coverage of forecastColumns.ts

│ 🤖 AGENT                                 green accent
│ I will inspect the direct and indirect coverage.

│ ⚙️ TOOL EXECUTION                         amber accent
│ $ npm run test:coverage:target -- src/…
```

On narrow screens, long commands retain their original characters and can be
scrolled sideways. Consecutive message panels sit closer together than normal
article sections. A collapsed transcript uses the browser's native disclosure
marker:

```text
▸ Show background tool activity

▾ Show background tool activity
  │ TOOL ACTIVITY
  │ $ pwd
```

## Basic messages

Capture the message body, then pass it to the include. Put the opening and
closing `capture` tags directly next to the first and last character when those
newlines matter.

```liquid
{% capture prompt %}Assess the coverage of `frontend/tests/app/pages/forecast/domain/forecastColumns.ts`{% endcapture %}
{% include agent-message.html role="user" content=prompt %}

{% capture response %}I'm using the frontend coverage-assessment guidance because
this is a direct/indirect test-coverage review.{% endcapture %}
{% include agent-message.html role="agent" content=response %}

{% capture tool_output %}npm run test:coverage:target -- src/app/pages/forecast/utilities/forecastColumns.ts \
  tests/app/pages/forecast/domain/forecastColumns.spec.ts{% endcapture %}
{% include agent-message.html role="tool" content=tool_output %}
```

Valid roles are `user`, `agent`, and `tool`. An omitted or unknown role is
rendered as `agent`.

### Readable captures without extra whitespace

`capture` preserves every character between its tags. To indent the Liquid
structure without inserting a leading or trailing line break into the
transcript, use Liquid's whitespace-control dashes on the `capture` tags. Keep
the actual transcript text exactly where it belongs; its indentation remains
literal.

```liquid
{% capture response -%}
  {% raw %}I’m checking both paths now,
  with this intentional indentation.{% endraw %}
{%- endcapture %}
{% include agent-message.html role="agent" content=response %}
```

For a captured rendered include, use the same pattern:

```liquid
{% capture activity -%}
  {%- include agent-message.html role="tool" content=command collapsible="true" summary="Show tool execution" %}
{%- endcapture %}
```

## Literal Liquid, HTML, Markdown, and Unicode

The component escapes its body and puts it in `pre > code`. Markdown markers,
HTML tags, and scripts therefore display as text and cannot execute. Liquid must
be protected before the include receives it; wrap the capture body in `raw`.

```liquid
{% capture transcript %}{% raw %}{{ variable }}
{% if condition %}
<script>const value = "hello";</script>
*This remains literal Markdown.*
  indented output
✅ done{% endraw %}{% endcapture %}
{% include agent-message.html role="tool" content=transcript %}
```

This is the recommended form for copied agent output because it does not require
escaping each brace or HTML character. Liquid's one unavoidable limitation is
that a raw block cannot itself contain `{% endraw %}`. For that rare transcript,
split the capture around the delimiter and construct it with Liquid:

```liquid
{% capture endraw_delimiter %}{{ '{%' }} endraw %}{% endcapture %}
{% capture transcript %}{% raw %}Text before the delimiter.
{% endraw %}{{ endraw_delimiter }}{% raw %}
Text after the delimiter.{% endraw %}{% endcapture %}
```

## Collapse one message

Use `collapsible="true"` and provide useful summary text. Add `open="true"` when
the message should start expanded.

```liquid
{% capture output %}npm test
34 tests passed{% endcapture %}
{% include agent-message.html
  role="tool"
  content=output
  collapsible="true"
  summary="Show test command and output"
%}
```

The component renders native `<details>` and `<summary>` elements: it needs no
JavaScript and is keyboard accessible. The summary is visible in the collapsed
state; the transcript is already present in the HTML and appears unchanged when
expanded.

## Render Markdown inside an agent message

When a `role="agent"` reply contains Markdown headings, emphasis, lists, or
fenced code blocks, pass `render_markdown="true"` so `content` and `after_table`
render through Jekyll's `markdownify` filter inside `.agent-message__markdown`:

```liquid
{% capture response %}{% raw %}## Summary

- Kept **strict** types on `typedState.get`.
- Verified with `tsc -b`.

```typescript
type Assignable<From, To> = [From] extends [To] ? true : false;
```
{% endraw %}{% endcapture %}
{% include agent-message.html role="agent" render_markdown="true" content=response %}
```

Keep the default preformatted mode (omit `render_markdown`) for:

- `role="tool"` outputs and shell logs.
- `role="user"` raw CLI prompts (especially those starting with `>`).
- Any block whose purpose is to display literal Markdown source (for example,
  above a `markdown-embed.html` preview).

When normalizing copy-pasted terminal output for `render_markdown="true"`:

- Replace Unicode `•` bullets with Markdown `-` lists (and indent nested items).
- Wrap code snippets in fenced blocks (```` ```java ````, ```` ```typescript ````).
- Wrap inline generic types such as `` `List<HotelScenario>` `` in backticks so
  Kramdown does not treat `<...>` as raw HTML tags.
- Escape standalone section numbers (e.g. `2\. Heading`) when a numbered
  section continues from an earlier message so HTML does not restart the list at `1.`.

## Render a transcript table

Capture the table as Markdown separately from the surrounding transcript. Pass
it as `table` and give the scrollable region an accessible `table_label`. Use
`after_table` for the transcript text that follows the table. The `table`
parameter always renders through `markdownify` (including inline code with
quotes), and pairs cleanly with `render_markdown="true"` on the surrounding
`content` and `after_table`.

```liquid
{% capture table %}
| Aspect | Current design | Proposed design |
| --- | --- | --- |
| Cohesion | Rule spans several classes. | One class owns the rule. |
{% endcapture %}
{% include agent-message.html role="agent" render_markdown="true" content=before table=table table_label="Design comparison" after_table=after %}
```

## Separate transcripts from article prose with HTML comments

Because Markdown inside `{% capture %}` blocks can look very similar to the
surrounding article Markdown when editing a post or lab, wrap every contiguous
transcript block (human prompt, agent reply, and tool-activity includes) with
HTML comment banners:

```liquid
<!-- ==================== AGENT TRANSCRIPT ==================== -->

{% capture prompt %}{% raw %}> assess the coverage of forecastColumns.ts{% endraw %}{% endcapture %}
{% include agent-message.html role="user" content=prompt %}

{% capture response %}{% raw %}I will inspect the target and its direct and indirect tests.{% endraw %}{% endcapture %}
{% include agent-message.html role="agent" render_markdown="true" content=response %}

<!-- ===================== POST CONTENT ===================== -->
```

- Use `POST CONTENT` in `_i18n/es/_posts/` and `LAB CONTENT` in `_i18n/es/_labs/`.
- You may include a short label in the opening banner when helpful, e.g.
  `<!-- ==================== AGENT TRANSCRIPT: Mutant report ==================== -->`.
- Place the markers outside `{% capture %}...{% endcapture %}` and
  `{% raw %}...{% endraw %}` blocks; omit the closing `POST CONTENT` /
  `LAB CONTENT` marker only when no article prose follows the transcript.

## Collapse a group of messages

Capture the rendered message includes, not raw transcript text, and give that
capture to `agent-details.html`. This ensures each body remains escaped.

```liquid
{% capture background_activity %}
  {% capture command %}{% raw %}pwd
find .. -name AGENTS.md -print{% endraw %}{% endcapture %}
  {% include agent-message.html role="tool" content=command %}

  {% capture result %}Found repository instructions.{% endcapture %}
  {% include agent-message.html role="agent" content=result %}
{% endcapture %}
{% include agent-details.html
  summary="Show background activity"
  content=background_activity
%}
```

Use `open="true"` on `agent-details.html` to expand the group initially.

## Attach tool activity to an agent response

Capture a rendered, collapsible tool message and pass it as `activity` to the
agent message. The tool panel appears directly below that response and starts
collapsed.

```liquid
{% capture command %}{% raw %}npm test{% endraw %}{% endcapture %}
{% capture activity %}{% include agent-message.html role="tool" content=command collapsible="true" summary="Show tool execution" %}{% endcapture %}
{% capture response %}I’ll run the focused checks first.{% endcapture %}
{% include agent-message.html role="agent" content=response activity=activity %}
```

To attach one disclosure containing several tool messages, capture the rendered
messages, wrap them in `agent-details.html`, and pass that rendered group as the
activity:

```liquid
{% capture tool_messages -%}
  {%- include agent-message.html role="tool" content=first_command %}
  {%- include agent-message.html role="tool" content=second_command %}
{%- endcapture %}
{% capture activity -%}
  {%- include agent-details.html summary="Show tool activity" content=tool_messages %}
{%- endcapture %}
{% include agent-message.html role="agent" content=response activity=activity %}
```

## Complete post excerpt

```liquid
The following is the relevant part of the session.

<!-- ==================== AGENT TRANSCRIPT ==================== -->

{% capture prompt %}Assess the coverage of `forecastColumns.ts`.{% endcapture %}
{% include agent-message.html role="user" content=prompt %}

{% capture response %}I will inspect the target and its direct and indirect tests.{% endcapture %}
{% include agent-message.html role="agent" render_markdown="true" content=response %}

{% capture command %}{% raw %}npm run test:coverage:target -- src/app/pages/forecast/domain/forecastColumns.ts{% endraw %}{% endcapture %}
{% include agent-message.html role="tool" content=command collapsible="true" summary="Show coverage command" %}

<!-- ===================== POST CONTENT ===================== -->

The command confirmed the branch is protected by its direct tests.
```

## Rules of thumb

- Use normal article Markdown for commentary; reserve transcript panels for the
  actual record.
- Mark every transition between article prose and contiguous transcript blocks
  with `<!-- ==================== AGENT TRANSCRIPT ==================== -->` and
  `<!-- ===================== POST CONTENT ===================== -->` (or
  `LAB CONTENT` in `_labs/`).
- Use `render_markdown="true"` on `role="agent"` messages that contain
  structured Markdown; keep the default preformatted mode for `role="tool"`,
  raw CLI prompts, and literal Markdown source.
- Keep important prompts and conclusions expanded. Collapse noisy tool output or
  secondary exchanges.
- Always route transcript text through `agent-message.html`; do not place it
  directly in `agent-details.html`.
- Use the explicit `table` parameter (with `table_label`) for transcript tables
  so they render inside an accessible horizontally scrollable region.
- Copying the code area preserves the body text. The visual role label is not
  part of that text.
