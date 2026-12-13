Markdown preview for Far Manager
================================

Press **Alt+F3** on a `.md` file to see it *rendered*: markers are gone,
paragraphs are reflowed to the window width and ~~raw syntax~~ turns into colors.
Links show their target: [Far Manager](https://www.farmanager.com/),
autolinks too: <https://github.com/colorer/FarColorer>.

## Lists and tasks

- First level item that is long enough to wrap onto the next line when the
  window is narrow, with `inline code` and **strong text**
  - Second level
    - Third level
- [ ] An open task
- [x] A finished task

1. Numbered item
2. Another one

## Quotes and alerts

> A quote with *emphasis*.
> > And a nested quote.

> [!TIP]
> GitHub alerts get a colored label.

## Tables

| Feature        | Status | Notes                                              |
|:---------------|:------:|---------------------------------------------------:|
| Box drawing    | done   | columns aligned, long cells wrapped                |
| Inline markup  | done   | **bold**, *italic*, `code` inside cells             |
| Escaped pipe   | done   | `a \| b` stays in one cell                          |

## Code

```python
def greet(name):
    # fenced code keeps FarColorer's highlighting
    return f"Hello, {name}!"
```

---

Footnotes[^1] and HTML entities &mdash; like &copy; &rarr; are converted.

[^1]: The footnote text.
