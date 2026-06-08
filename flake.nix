{
  "description" = "NixOS config";

  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs/nixos-unstable";
    caelestia-shell = {
      url = "github:caelestia-dots/shell";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    zen-browser = {
      url = "github:youwen5/zen-browser-flake";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs = { self, nixpkgs, caelestia-shell, zen-browser, ...}@inputs:
    let
      system = "x86_64-linux";

      fixPropertyChanges = builtins.toFile "fix-property-changes.py" ''
        import re, os, sys
        from collections import OrderedDict

        def convert(content):
            result = []
            i = 0
            while i < len(content):
                m = re.search(r'([ \t]*)PropertyChanges\s*\{', content[i:])
                if not m:
                    result.append(content[i:])
                    break
                result.append(content[i:i + m.start()])
                indent = m.group(1)
                block_start = i + m.end()
                depth, j = 1, block_start
                while j < len(content) and depth > 0:
                    if content[j] == '{': depth += 1
                    elif content[j] == '}': depth -= 1
                    j += 1
                block_inner = content[block_start:j-1]
                lines = block_inner.split('\n')
                new_style, old_style, has_target, prop_indent = [], [], False, '    '
                for line in lines:
                    s = line.strip()
                    if not s or s.startswith('//'):
                        old_style.append(line)
                        continue
                    if s.startswith('target:'):
                        has_target = True
                        old_style.append(line)
                        continue
                    m2 = re.match(r'^(\s*)([a-z][a-zA-Z0-9]*)\.([a-zA-Z][a-zA-Z0-9_.]*)\s*:\s*(.+)$', line)
                    if m2 and not has_target:
                        prop_indent = m2.group(1)
                        new_style.append((m2.group(2), m2.group(3), m2.group(4)))
                    else:
                        old_style.append(line)
                if not new_style or has_target:
                    result.append('PropertyChanges {' + block_inner + '}')
                else:
                    groups = OrderedDict()
                    for obj, prop, val in new_style:
                        groups.setdefault(obj, []).append((prop, val))
                    blocks = []
                    for obj, props in groups.items():
                        b = [f'{indent}PropertyChanges {{', f'{prop_indent}target: {obj}']
                        for prop, val in props:
                            b.append(f'{prop_indent}{prop}: {val}')
                        b.append(f'{indent}}}')
                        blocks.append('\n'.join(b))
                    result.append('\n'.join(blocks))
                i = j
            return "".join(result)

        for root_dir, _, files in os.walk(sys.argv[1]):
            for fname in files:
                if not fname.endswith('.qml'):
                    continue
                path = os.path.join(root_dir, fname)
                try:
                    content = open(path).read()
                    new_content = convert(content)
                    if new_content != content:
                        open(path, 'w').write(new_content)
                        print(f'Patched: {path}', file=sys.stderr)
                except Exception as e:
                    print(f'Error {path}: {e}', file=sys.stderr)
      '';

      patchedCaelestiashell = caelestia-shell.packages.${system}.with-cli.overrideAttrs (old: {
        postInstall = (old.postInstall or "") + ''
          python3 ${fixPropertyChanges} $out/share/caelestia-shell
        '';
      });

    in {
      nixosConfigurations.nixos = nixpkgs.lib.nixosSystem {
        specialArgs = { inherit inputs; };
        modules = [
          ./configuration.nix
          {
            environment.systemPackages = [
              patchedCaelestiashell
              zen-browser.packages.${system}.default
            ];
          }
        ];
      };
    };
}
