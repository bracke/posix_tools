with Posix_Tools.Arguments;
with Posix_Tools.Host_Adapters.File_System;
with Version.Repository;

package body Posix_Tools.Commands.Rg.Ignore is
   use Ada.Strings.Unbounded;
   use type Version.Ignore.Source_Load_Status;

   package File_System renames Posix_Tools.Host_Adapters.File_System;

   function Relative_To (Ancestor, Path : String) return String;
   function Find_Repository (Starting_Path : String) return String;
   function Rule_Root (Root : String; Use_Parent : Boolean) return String;

   function Find_Repository (Starting_Path : String) return String is
      Current : Unbounded_String := To_Unbounded_String (File_System.Full_Name (Starting_Path));
   begin
      loop
         declare
            Git : constant String := Version.Repository.Resolve_Git_Dir (To_String (Current));
         begin
            if Git'Length > 0 then
               return Git;
            end if;
         end;
         declare
            Parent : constant String := File_System.Containing_Directory (To_String (Current));
         begin
            exit when Parent'Length = 0 or else Parent = To_String (Current);
            Current := To_Unbounded_String (Parent);
         end;
      end loop;
      return "";
   end Find_Repository;

   procedure Add_Directory
     (Self               : in out Policy;
      Directory          : String;
      Relative_Directory : String;
      Sources            : Source_Presence;
      Outcome            : in out Load_Outcome);

   function Relative_To (Ancestor, Path : String) return String is
      First : Positive := Ancestor'Length + 1;
   begin
      if Path = Ancestor then
         return "";
      end if;
      if First <= Path'Last
        and then (Path (First) = '/' or else Path (First) = '\')
      then
         First := First + 1;
      end if;
      declare
         Result : String := Path (First .. Path'Last);
      begin
         for Item of Result loop
            if Item = '\' then
               Item := '/';
            end if;
         end loop;
         return Result;
      end;
   end Relative_To;

   function Rule_Root (Root : String; Use_Parent : Boolean) return String is
      Full : constant String := File_System.Full_Name (Root);
   begin
      if not Use_Parent then
         return Full;
      end if;

      declare
         Git : constant String := Find_Repository (Full);
      begin
         if Git'Length > 0 then
            return File_System.Full_Name
              (Version.Repository.Root_Path (Version.Repository.Open_Git_Dir (Git)));
         end if;
      end;

      declare
         Current : Unbounded_String := To_Unbounded_String (Full);
      begin
         loop
            declare
               Parent : constant String :=
                 File_System.Containing_Directory (To_String (Current));
            begin
               exit when Parent'Length = 0 or else Parent = To_String (Current);
               Current := To_Unbounded_String (Parent);
            end;
         end loop;
         return To_String (Current);
      end;
   end Rule_Root;

   procedure Add_Directory
     (Self               : in out Policy;
      Directory          : String;
      Relative_Directory : String;
      Sources            : Source_Presence;
      Outcome            : in out Load_Outcome)
   is
      procedure Add
        (Name       : String;
         Kind       : Version.Ignore.Rule_Source_Kind;
         Precedence : Integer;
         Present    : Boolean;
         Enabled    : Boolean);

      procedure Add
        (Name       : String;
         Kind       : Version.Ignore.Rule_Source_Kind;
         Precedence : Integer;
         Present    : Boolean;
         Enabled    : Boolean)
      is
         Result : Version.Ignore.Source_Load_Result;
         Path   : constant String := File_System.Child_Path (Directory, Name);
      begin
         --  Version.Ignore must canonicalize a candidate before it can reject
         --  symbolic links.  Avoid that comparatively expensive path walk for
         --  the overwhelmingly common missing-source case.
         if not Enabled
           or else (Sources.Known and then not Present)
           or else (not Sources.Known and then not File_System.Exists (Path))
         then
            return;
         end if;

         Version.Ignore.Add_File
           (Builder    => Self.Builder,
            Path       => Path,
            Base_Dir   => Relative_Directory,
            Kind       => Kind,
            Precedence => Precedence,
            Result     => Result);

         if Result.Status = Version.Ignore.Source_Loaded then
            Outcome.Sources_Loaded := Outcome.Sources_Loaded + 1;
            Outcome.Rules_Added := Outcome.Rules_Added + Result.Rules_Added;
         elsif Result.Status not in
           Version.Ignore.Source_Not_Found
           | Version.Ignore.Source_Skipped_Symbolic_Link
         then
            Outcome.Had_Error := True;
         end if;
      end Add;
   begin
      Add
        (".gitignore", Version.Ignore.Gitignore_Source, 10, Sources.Gitignore, Self.Gitignore);
      Add (".ignore", Version.Ignore.Ignore_Source, 20, Sources.Ignore, Self.Ignore_File);
      Add (".rgignore", Version.Ignore.Rgignore_Source, 30, Sources.Rgignore, Self.Rgignore);
   end Add_Directory;

   procedure Initialize
     (Self             : in out Policy;
      Root             : String;
      Case_Insensitive : Boolean := False;
      Use_Gitignore    : Boolean := True;
      Use_Ignore       : Boolean := True;
      Use_Rgignore     : Boolean := True;
      Use_Parent       : Boolean := True;
      Use_Global       : Boolean := True;
      Use_Repo_Exclude : Boolean := True;
      Require_Git      : Boolean := False;
      Repository_Anchor : String := "")
   is
      function Repository_Is_Present return Boolean;

      function Repository_Is_Present return Boolean is
      begin
         return
           Find_Repository (Root)'Length > 0
           or else
             (Repository_Anchor'Length > 0
              and then Find_Repository (Repository_Anchor)'Length > 0);
      end Repository_Is_Present;

      Full_Root   : constant String := File_System.Full_Name (Root);
      Rules_Root  : constant String := Rule_Root (Root, Use_Parent);
      Root_Git_Dir : constant String := Find_Repository (Full_Root);
      Anchor_Git_Dir : constant String :=
        (if Root_Git_Dir'Length > 0 or else Repository_Anchor'Length = 0
         then ""
         else Find_Repository (Repository_Anchor));
      Git_Dir     : constant String :=
        (if Root_Git_Dir'Length > 0 then Root_Git_Dir else Anchor_Git_Dir);
      Repository_Root : constant String :=
        (if Git_Dir'Length = 0
         then Full_Root
         else Version.Repository.Root_Path (Version.Repository.Open_Git_Dir (Git_Dir)));
      Git_Enabled : constant Boolean :=
        Use_Gitignore and then (not Require_Git or else Repository_Is_Present);
      Directories : Posix_Tools.Arguments.Vector;
   begin
      Version.Ignore.Initialize (Self.Builder, Rules_Root, Case_Insensitive);
      if Git_Enabled and then Use_Global and then Use_Repo_Exclude then
         Version.Ignore.Add_Repository_Excludes (Self.Builder, Repository_Root);
      elsif Git_Enabled and then Use_Global then
         Version.Ignore.Add_Global_Excludes (Self.Builder, Repository_Root);
      elsif Git_Enabled and then Use_Repo_Exclude then
         Version.Ignore.Add_Repository_Info_Exclude (Self.Builder, Repository_Root);
      end if;
      Self.Gitignore := Git_Enabled;
      Self.Ignore_File := Use_Ignore;
      Self.Rgignore := Use_Rgignore;
      Self.Query_Prefix := To_Unbounded_String (Relative_To (Rules_Root, Full_Root));
      Self.Initial_Load := (others => <>);

      if Use_Parent and then Full_Root /= Rules_Root then
         declare
            Current : Unbounded_String := To_Unbounded_String (Full_Root);
         begin
            loop
               declare
                  Parent : constant String :=
                    File_System.Containing_Directory (To_String (Current));
               begin
                  exit when Parent'Length = 0 or else Parent = To_String (Current);
                  Directories.Prepend (Parent);
                  exit when Parent = Rules_Root;
                  Current := To_Unbounded_String (Parent);
               end;
            end loop;
         end;

         for Directory of Directories loop
            Add_Directory
              (Self,
               Directory,
               Relative_To (Rules_Root, Directory),
               (others => False),
               Self.Initial_Load);
         end loop;
      end if;

      Self.Rules := Version.Ignore.Snapshot (Self.Builder);
      Self.Is_Initialized := True;
   end Initialize;

   procedure Enter_Directory
     (Self               : in out Policy;
      Directory          : String;
      Relative_Directory : String;
      Outcome            : out Load_Outcome;
      Sources            : Source_Presence := (others => False))
   is
      Previously_Loaded : constant Natural := Self.Initial_Load.Rules_Added;
   begin
      Outcome := Self.Initial_Load;
      Self.Initial_Load := (others => <>);
      if not Self.Is_Initialized then
         Outcome.Had_Error := True;
         return;
      end if;

      declare
         Base : constant String :=
           (if Length (Self.Query_Prefix) = 0
            then Relative_Directory
            elsif Relative_Directory'Length = 0
            then To_String (Self.Query_Prefix)
            else To_String (Self.Query_Prefix) & "/" & Relative_Directory);
      begin
         Add_Directory (Self, Directory, Base, Sources, Outcome);
      end;
      --  Snapshot sorts and copies the accumulated rule set.  Most visited
      --  directories contain no ignore source, so keep the existing immutable
      --  view unless this directory actually contributed a rule.
      if Outcome.Rules_Added > Previously_Loaded then
         Self.Rules := Version.Ignore.Snapshot (Self.Builder);
      end if;
   end Enter_Directory;

   procedure Add_Explicit_File
     (Self    : in out Policy;
      Path    : String;
      Outcome : out Load_Outcome)
   is
      Result : Version.Ignore.Source_Load_Result;
   begin
      Outcome := (others => <>);
      if not Self.Is_Initialized then
         Outcome.Had_Error := True;
         return;
      end if;
      Version.Ignore.Add_File
        (Builder    => Self.Builder,
         Path       => Path,
         Base_Dir   => To_String (Self.Query_Prefix),
         Kind       => Version.Ignore.Explicit_Source,
         Precedence => 40,
         Result     => Result);
      if Result.Status = Version.Ignore.Source_Loaded then
         Outcome.Sources_Loaded := 1;
         Outcome.Rules_Added := Result.Rules_Added;
         Self.Rules := Version.Ignore.Snapshot (Self.Builder);
      elsif Result.Status /= Version.Ignore.Source_Not_Found then
         Outcome.Had_Error := True;
      else
         Outcome.Had_Error := True;
      end if;
   end Add_Explicit_File;

   function Evaluate
     (Self          : Policy;
      Relative_Path : String;
      Is_Directory  : Boolean;
      Parent_Ignored : Boolean := False;
      Need_Provenance : Boolean := True) return Decision
   is
   begin
      if not Parent_Ignored and then Version.Ignore.Is_Empty (Self.Rules) then
         return (others => <>);
      end if;

      declare
         Query : constant String :=
           (if Length (Self.Query_Prefix) = 0
            then Relative_Path
            else To_String (Self.Query_Prefix) & "/" & Relative_Path);
      begin
         if Need_Provenance then
            declare
               Match : constant Version.Ignore.Match_Result :=
                 Version.Ignore.Match_Within
                   (Self.Rules, Query, Is_Directory, To_String (Self.Query_Prefix));
            begin
               return (Is_Ignored => Match.Is_Ignored, Match => Match);
            end;
         elsif Parent_Ignored then
            return (Is_Ignored => True, Match => <>);
         elsif Length (Self.Query_Prefix) > 0 then
            --  Is_Ignored_In deliberately has no explicit-root boundary.  A
            --  parent rule may exclude the selected root itself, while ripgrep
            --  must still enter it.  Retain boundary-aware evaluation for this
            --  less common subroot case and discard provenance afterwards.
            return
              (Is_Ignored =>
                 Version.Ignore.Match_Within
                   (Self.Rules,
                    Query,
                    Is_Directory,
                    To_String (Self.Query_Prefix)).Is_Ignored,
               Match      => <>);
         else
            return
              (Is_Ignored =>
                 Version.Ignore.Is_Ignored_In
                   (Self.Rules, Query, Is_Directory, Parent_Ignored),
               Match      => <>);
         end if;
      end;
   end Evaluate;
end Posix_Tools.Commands.Rg.Ignore;
