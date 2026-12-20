# Encoding

status: active

## Trigger

Use when output, paths, or inline code may contain non-ASCII text, when a child tool writes to a redirected stream, when console code pages differ from UTF-8 output, or when writing files that other tools parse (JSON, configs).

## Safe Shape

- Three different encodings are involved on Windows: the console code page (`chcp`, often 936 on zh-CN), the ANSI code page (`GetACP`, also 936), and the .NET / PowerShell output encoding (`[Console]::OutputEncoding`, `$OutputEncoding`). Setting `chcp 65001` only changes the console code page; native tools that write through the ANSI code page (old JDKs, some C runtimes) still emit GBK bytes.
- Prefer making the producer emit UTF-8: Python `PYTHONIOENCODING=utf-8` and `PYTHONUTF8=1`; JVM `-Dfile.encoding=UTF-8 -Dstdout.encoding=UTF-8 -Dstderr.encoding=UTF-8` (stdout/stderr properties need JDK 19+) or redirect through `cmd /c chcp 65001>nul && ...`.
- PowerShell 5.1: `Set-Content -Encoding UTF8` and `Out-File -Encoding UTF8` write a UTF-8 BOM, and `Out-File` defaults to UTF-16LE. PowerShell 7: `-Encoding UTF8` is BOM-less. For files consumed by other tools, write BOM-less UTF-8 explicitly: `[IO.File]::WriteAllText($path, $text, [Text.UTF8Encoding]::new($false))`, or on PowerShell 7 use `-Encoding utf8NoBOM`.
- A generic collector cannot infer the encoding of an unknown native tool from the bytes alone. Prefer UTF-8 at the producer; decode a `U+FFFD` / mojibake result as an encoding failure, not as valid output.
- Keep tests for Chinese output and paths.

## Failure Signals

- mojibake, `U+FFFD` (replacement character), or `UnicodeEncodeError` / `UnicodeDecodeError`
- non-ASCII output disappears or is replaced
- `Unexpected token '\uFEFF'` or JSON parse failures on files written by a script (UTF-8 BOM)
- child process output looks garbled only when redirected, not in an interactive console
