# Markdown preview for Far Manager

A [Far Manager 3](https://www.farmanager.com/) macro that shows a `.md` file **rendered** in the console: the inline markup is gone and shown as color, paragraphs are reflowed to the window width, and tables are drawn with box characters.

![preview](demo/preview.png)

Press **Alt+F3** in the editor on a `.md` file, or on a `.md` file in a panel. The preview opens in a read-only editor window. Close it with Esc to return to the source.

## What it renders

- `**strong**`, `*em*`, `` `code` ``, `~~strike~~`: markers removed, text colored
- links: `text (url)`, autolinks, reference links, footnotes `[1]`
- headings without `#`: H1/H2 as colored bands, H3 yellow, H4-H6 white; setext headings too
- lists with bullets `•` `◦` `▪`, numbered lists, tasks `☐` / `☑`, all reflowed with a hanging indent
- quotes with a `▌` bar, nested quotes, GitHub alerts (`> [!NOTE]` ...)
- GFM tables: aligned columns (`:--`, `:-:`, `--:`), long cells wrapped, escaped `\|`, inline markup in cells
- fenced code blocks kept as they are, so [FarColorer](https://github.com/colorer/FarColorer) highlights them by language
- HTML blocks and inline tags dropped, `<img>` and images as `[image: alt]`, badges without their URLs
- HTML entities (`&mdash;`, `&#169;`, ...)

The words the preview adds (`image`, alert labels) follow Far's interface language: English, Polish or Russian. Set `MDPREVIEW_LANG=en|pl|ru` to override.

## Requirements

- Far Manager 3 with LuaMacro (standard)
- FarColorer with its default base (ships with Far)

## Install

Close Far, then in PowerShell:

```powershell
.\install.ps1
```

It copies:

| File | To | Notes |
|---|---|---|
| `MarkdownPreview.lua` | `%FARPROFILE%\Macros\scripts\` | the macro; no admin needed |
| `mdpreview.hrc` | `<Far>\Plugins\FarColorer\base\auto\` | colors tables, lists, quotes and code; needs admin when Far is in Program Files |

Pass `-FarDir <folder>` if Far is not in Program Files. Without `mdpreview.hrc` the preview still works, only the block structure is not colored.

## How it works

The macro parses the Markdown and writes the result to a temporary `*.mdpv` file, opens it in the editor, and adds the inline colors with `editor.AddColor`. FarColorer colors that file with the `mdpreview` type from `mdpreview.hrc`, which reuses the regions of the stock `markdown` type (and its fenced-code highlighting). The temporary file is deleted when the window closes.

## Colors

The inline colors come from one of three palettes in `MarkdownPreview.lua` (`PALETTES`), matching FarColorer's console styles:

| Palette | Used for FarColorer styles |
|---|---|
| `blue` | `default`, `blue`, and every other style |
| `black` | `black`, `hack`, `mirror` |
| `white` | `white`, `gray` |

The macro reads the style name from FarColorer's settings. Set `MDPREVIEW_THEME=blue|black|white` to choose a palette yourself, or edit `PALETTES` to change the colors. Tables, lists, quotes and code blocks are colored by FarColorer, so they always follow the active style.

## Limits

- It is a preview, not a full CommonMark renderer: nested block structures inside list items, raw HTML layout and math are simplified.
- An unclosed string or comment inside a fenced code block makes FarColorer color the rest of the file as that construct ([colorer/Colorer-library#53](https://github.com/colorer/Colorer-library/issues/53)).

## License

`MarkdownPreview.lua` and `install.ps1`: MIT, see [LICENSE](LICENSE). `mdpreview.hrc`: LGPL-2.1, like the Colorer schemes it builds on.
