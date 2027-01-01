--  How this host spells the separator between pathname components, for
--  command algorithms that must accept a host spelling where POSIX writes '/'.
package Posix_Tools.Host_Adapters.Path_Separators is
   --  The host's own separator: '/' on POSIX hosts, '\' on Windows.
   function Directory_Separator return Character;

   --  Posix_Tools.Paths.Basename of a path as the host spells it: where the
   --  separator is '\', either slash separates and a drive ("C:") is no part
   --  of the name.
   function Leaf_Name (Path : String; Separator : Character := Directory_Separator) return String;

   --  Posix_Tools.Paths.Dirname of a path as the host spells it. What is left
   --  of a path with a drive keeps it: "C:\file" is in "C:/".
   function Parent_Name (Path : String; Separator : Character := Directory_Separator) return String;

   --  Whether a resolved path is a root, which no command may remove: "/", or
   --  on Windows a drive's or a share's.
   function Is_Root (Path : String) return Boolean;
end Posix_Tools.Host_Adapters.Path_Separators;
