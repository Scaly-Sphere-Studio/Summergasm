# SGM for VS Code

Syntax highlighting for Summergasm material scripts (`.sgm`). It colors keywords, types, nodes (`Noise.simplex`, `Color.ramp`, ...), named arguments and their options, hex colors, settings, `output.*`, templates and imports. The bodies of `glsl fn` get GLSL coloring when a GLSL extension is installed.

Install it on Windows from this folder:

```
mklink /J "%USERPROFILE%\.vscode\extensions\summergasm.sgm-language-0.1.0" "%CD%"
```

Then reload VS Code (*Developer: Reload Window*).
