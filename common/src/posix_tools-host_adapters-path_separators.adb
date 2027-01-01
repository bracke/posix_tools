with Hostkit.Fs;
with Hostkit.Path_Text;
with Posix_Tools.Paths;

package body Posix_Tools.Host_Adapters.Path_Separators is
   --  How many characters of Path name a drive: 2 or none.
   function Drive_Length (Path : String; Separator : Character) return Natural;

   --  Path after its drive, every separator written '/'.
   function Plain (Path : String; Separator : Character) return String;

   function Directory_Separator return Character is
   begin
      return Hostkit.Fs.Separator;
   end Directory_Separator;

   function Drive_Length (Path : String; Separator : Character) return Natural is
     (if Separator = '\'
        and then Path'Length >= 2
        and then Path (Path'First) in 'A' .. 'Z' | 'a' .. 'z'
        and then Path (Path'First + 1) = ':'
      then 2
      else 0);

   function Plain (Path : String; Separator : Character) return String is
      Result : String := Path (Path'First + Drive_Length (Path, Separator) .. Path'Last);
   begin
      for C of Result loop
         if C = Separator then
            C := '/';
         end if;
      end loop;
      return Result;
   end Plain;

   function Leaf_Name (Path : String; Separator : Character := Directory_Separator) return String is
     (Posix_Tools.Paths.Basename (Plain (Path, Separator)));

   function Parent_Name (Path : String; Separator : Character := Directory_Separator) return String is
     (Path (Path'First .. Path'First + Drive_Length (Path, Separator) - 1)
      & Posix_Tools.Paths.Dirname (Plain (Path, Separator)));

   function Is_Root (Path : String) return Boolean is
     (Path /= "" and then Path'Length <= Hostkit.Path_Text.Root_Length (Path));
end Posix_Tools.Host_Adapters.Path_Separators;
