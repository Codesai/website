#!/usr/bin/env ruby
# frozen_string_literal: true

require "cgi"
require "jekyll"
require "tmpdir"

source = File.expand_path("..", __dir__)
destination = File.join(Dir.mktmpdir, "site")
site = Jekyll::Site.new(Jekyll.configuration("source" => source, "destination" => destination))

def render(site, source)
  site.liquid_renderer
      .file("agent-transcript-test-#{source.hash}")
      .parse(source)
      .render!(site.site_payload, registers: { site: site })
end

def assert(condition, message)
  raise message unless condition
end

transcript = "  npm run test -- --grep '🧪'\n{{ variable }}\n<script>const value = \"hello\";</script>\n"
rendered_message = render(site, <<~LIQUID)
  {% capture transcript %}{% raw %}#{transcript}{% endraw %}{% endcapture %}
  {% include agent-message.html role="tool" content=transcript %}
LIQUID

encoded_message = rendered_message.match(/<code>(.*?)<\/code>/m)&.captures&.first
assert(encoded_message, "agent-message did not render a code element")
assert(CGI.unescapeHTML(encoded_message) == transcript, "agent-message changed transcript text")
assert(!rendered_message.include?("<script>"), "agent-message did not escape HTML")
assert(rendered_message.include?("data-agent-message-label=\"⚙️ Tool execution\""), "agent-message did not expose its role")

rendered_indented_capture = render(site, <<~LIQUID)
  {% capture transcript -%}
    {% raw %}#{transcript}{% endraw %}
  {%- endcapture %}
  {% include agent-message.html role="tool" content=transcript %}
LIQUID
encoded_indented_capture = rendered_indented_capture.match(/<code>(.*?)<\/code>/m)&.captures&.first
assert(CGI.unescapeHTML(encoded_indented_capture) == transcript, "indented capture changed transcript text")

rendered_collapsible_message = render(site, <<~LIQUID)
  {% capture transcript %}Short output{% endcapture %}
  {% include agent-message.html role="tool" content=transcript collapsible="true" summary="Show tool activity" open="true" %}
LIQUID
assert(rendered_collapsible_message.include?("<details class=\"agent-message__details\" open>"), "agent-message did not open when requested")
assert(rendered_collapsible_message.include?("<summary>Show tool activity</summary>"), "agent-message changed its summary")

rendered_details = render(site, <<~LIQUID)
  {% capture tool_output %}pwd
  find .. -name AGENTS.md -print{% endcapture %}
  {% capture messages %}{% include agent-message.html role="tool" content=tool_output %}{% endcapture %}
  {% include agent-details.html summary="Show tool activity" content=messages %}
LIQUID
assert(rendered_details.include?("<details class=\"agent-details\">"), "agent-details did not render")
assert(rendered_details.include?("<summary>Show tool activity</summary>"), "agent-details changed its summary")
assert(rendered_details.include?("<article class=\"agent-message agent-message--tool\""), "agent-details did not keep nested messages")

rendered_attached_activity = render(site, <<~LIQUID)
  {% capture command %}npm test{% endcapture %}
  {% capture activity %}{% include agent-message.html role="tool" content=command collapsible="true" summary="Show tool execution" %}{% endcapture %}
  {% capture response %}I’ll run the focused checks first.{% endcapture %}
  {% include agent-message.html role="agent" content=response activity=activity %}
LIQUID
assert(rendered_attached_activity.include?("<div class=\"agent-message__activity\">"), "agent-message did not attach activity")
assert(rendered_attached_activity.match?(/agent-message--agent.*agent-message--tool/m), "attached activity did not keep the tool message")

rendered_markdown_message = render(site, <<~LIQUID)
  {% capture intro %}{% raw %}## Heading

  See **bold** and `Paths<TState>`.{% endraw %}{% endcapture %}
  {% capture table %}{% raw %}
  | Mutant | Result |
  | --- | --- |
  | `"foo" → ""` | **Survived** |
  {% endraw %}{% endcapture %}
  {% capture outro %}{% raw %}- Item with `code`{% endraw %}{% endcapture %}
  {% include agent-message.html role="agent" render_markdown="true" content=intro table=table table_label="Example table" after_table=outro %}
LIQUID
assert(rendered_markdown_message.include?("<div class=\"agent-message__markdown\">"), "agent-message did not render markdown wrapper")
assert(rendered_markdown_message.include?("<strong>bold</strong>"), "agent-message did not render markdown bold")
assert(rendered_markdown_message.match?(/<code[^>]*>Paths&lt;TState&gt;<\/code>/), "agent-message did not escape generics inside inline code")
assert(!rendered_markdown_message.include?("&amp;quot;"), "agent-message double-escaped quotes inside table code")
assert(rendered_markdown_message.match?(/<li>Item with <code[^>]*>code<\/code><\/li>/), "agent-message did not render markdown after_table")

puts "Agent transcript include checks passed."
