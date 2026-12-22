set default-list
set quiet
set shell := ['bash', '-euo', 'pipefail', '-c']

[doc('Serve the docs site locally with live reload')]
serve:
    zensical serve -f "{{ source_directory() }}/zensical.toml"

[doc('Build the docs site strictly, like CI')]
build:
    zensical build --clean --strict -f "{{ source_directory() }}/zensical.toml"

[arg('check', long='check', value='--check')]
[doc('Regenerate the app tables on the Applications page from kubernetes/apps (--check: only verify)')]
apps check='':
    uv run --script "{{ source_directory() }}/scripts/applications.py" {{ check }}

[arg('check', long='check', value='--check')]
[doc('Regenerate the glossary tooltips in docs/includes/abbreviations.md from the Glossary page (--check: only verify)')]
glossary check='':
    uv run --script "{{ source_directory() }}/scripts/glossary.py" {{ check }}

[arg('check', long='check', value='--check')]
[doc('Regenerate the Just recipes page from the justfiles (--check: only verify)')]
recipes check='':
    uv run --script "{{ source_directory() }}/scripts/recipes.py" {{ check }}
