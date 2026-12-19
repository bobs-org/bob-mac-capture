# Record fixtures

Generated from a real Bob; never hand-edit the JSON.

- bob: bob 0.10.0+unstamped
- albums: eat (restaurant, 🍽️, owner body) + podcasts (podcast, 🎙️, owner dev) + movies (movie, 🎬, owner body) +
  single (item, owner body; one current record and no siblings),
  companions default [[kelly]]; eat also has described flat and depth-two choices,
  one deliberately undescribed field, one mixed described/undescribed choice field,
  bounded number and non-suggest text fields, and no config records: block
- vault: eat.md + podcasts.md + movies.md + single.md album notes, eat/nagi.md (with ## Evidence),
  eat/ramen_ya.md, eat/cafe_moo.md, eat/pizza_roma.md, eat/taco_luna.md,
  eat/thai_orchid.md, eat/burger_joint.md, eat/sushi_den.md, eat/ninja_sushi.md,
  podcasts/techmeme.md, single/only.md (the sole record in its album, so bare `+`
  truthfully has zero siblings); dev.md has ID-bearing Plan dinner and ID-less Book a
  table tasks
- rules vault: root.md + dev.md (parent root) + love.md (parent dev) areas and
  the trail root album (status choice rules, required values: area field)
- clock: 2026-10-30 09:00:00, TZ=UTC0, isolated XDG dirs, scratch vault only
- command shapes: capture-parse (including field/value caret drafts,
  the choice-field caret,
  optional visited:: caret with all required fields set, also completed
  at the draft's end without -n or -F,
  existing-record @eat/nagi, title-first update with status:: liked,
  bare-album Blaze @eat refusal, title-less @eat/ record route, title-bearing
  movie incomplete "The Little Mermaid @movies/ " plus buy-milk/empty
  variants, Blaze @eat/ incomplete, and the "The Little Mermaid @mo"
  partial-route parse, plus create/update editor-assist drafts),
  capture-complete (caret, -n, -F, route, section, create-route
  record_target including title-less @eat/, 7+ category values,
  url/number/plain-text values and a no-match suggest value,
  described flat/nested/mixed choice values and a filtered nested breadcrumb,
  current-value named edit, movie next-missing (mermaid, buy-milk, empty)
  and Blaze next-missing); create/update note bullets with [[d, [[de,
  accepted [[dev]], and (( (with --all-tasks for Task Wikilink rows),
  capture-rewrite (title-less @eat/ stays
  literal; record-note comma on @eat/nagi note text is record_ref;
  @cash, stays parent_task),
  capture-complete record_ref (+, exact +ninja_sushi with
  initial_selection none, empty +zzzz, and bare + in single/only with no rows),
  matching bare-plus capture-parse and record_ref comma-rewrite fixtures,
  record_tag (- note #hi),
  record_section (- #Evi against the Evidence heading; - #hi hide
  utility in section context), capture-rewrite of the plus draft for
  the record_ref sigil_alias_tip phrase,
  capture-parse of the exact +ninja_sushi draft,
  capture --dry-run of that draft (links_copy),
  capture --dry-run (restaurant with choice glyphs, aliased link,
  Unicode/quotes/colons, nested notes; podcast with no notes; two
  records; mixed task/record; missing, invalid, bare-album, and Blaze
  incomplete refusals; explicit empty optional; existing-record note
  append), one capture commit, capture-targets,
  rules-vault rule-filled parse, choice rule_effects, and area candidates
  (bare and lov-filtered)

Regeneration also refreshes older fixtures to the current Bob output:
grammar 29, album-index previews, omitted empty Notes headings, the movies
route/target, and current category suggestion ordering. The scratch tasks
shift the mixed capture's task locator.

Older-Bob fixtures (no record keys) are checked in by hand:
record-parse-old-bob.json, record-complete-old-bob.json,
record-targets-old-bob.json.

record-complete-choice-old-bob.json preserves a pre-description `record_value`
response for tolerant decoding and the compact one-line Mac choice well.
