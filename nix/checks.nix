{
  perSystem =
    { lib, self', ... }:
    {
      checks =
        lib.mapAttrs' (name: lib.nameValuePair "package-${name}") (self'.packages or { })
        // lib.mapAttrs' (name: lib.nameValuePair "devShell-${name}") (self'.devShells or { });
    };
}
