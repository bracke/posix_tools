with Ada.Directories;
with Ada.Text_IO;
with GNAT.OS_Lib;
with Project_Tools.Files;
with Project_Tools.Processes;
with Proof_Targets;
with Tooling_Checks;
with Tooling_Support;

package body Proof_Checks is
   use Tooling_Support;

   --  gnatprove's file-based proof cache: the proof project's object dir.
   function Proof_Cache return String is
     (Project_Tools.Files.Join (Root, "common/obj/proof/gnatprove-cache"));

   --  gnatprove's file cache is known to crash on Windows, so it stays off
   --  there.
   Use_Proof_Cache : constant Boolean :=
     GNAT.OS_Lib.Directory_Separator /= '\';

   --  How long one prover may take over one check. A level gives a second,
   --  which an Intel macOS runner needs for checks proved here in a fraction
   --  of one; the time is spent only where a check is not proved at once.
   Seconds_Per_Check : constant String := "30";

   --  GNATprove speed. -j0 uses every core (gnatprove defaults to one).
   --  Z3 goes first: it settles the nonlinear-arithmetic checks CVC5 can
   --  spend thousands of steps on, and CVC5 still follows for the rest;
   --  Alt-Ergo stays last, where its fast failures cost nothing.
   --  --memcached-server=file:<dir> (no server involved) keeps every proved
   --  result in common/obj/proof/gnatprove-cache and reuses it on later runs,
   --  so after an edit only the touched checks are proved again; CI saves and
   --  restores that folder between runs. The path must be absolute and the
   --  folder must exist, so Run creates it first.
   function Prove_Args
     (Unit_Name : String;
      Mode      : String;
      Level     : String := "1")
      return Project_Tools.Processes.Argument_Vectors.Vector
   is
      Args : Project_Tools.Processes.Argument_Vectors.Vector :=
        Project_Tools.Processes.Arguments
          ([Project_Tools.Processes.Argument ("-P"),
            Project_Tools.Processes.Argument ("posix_tools_proof.gpr"),
            Project_Tools.Processes.Argument ("-u"),
            Project_Tools.Processes.Argument (Unit_Name),
            Project_Tools.Processes.Argument ("--mode=" & Mode),
            Project_Tools.Processes.Argument ("--level=" & Level),
            Project_Tools.Processes.Argument ("--timeout=" & Seconds_Per_Check),
            Project_Tools.Processes.Argument ("--checks-as-errors=on"),
            Project_Tools.Processes.Argument ("--warnings=error"),
            Project_Tools.Processes.Argument ("-j0"),
            Project_Tools.Processes.Argument ("--prover=z3,cvc5,altergo")]);
   begin
      if Use_Proof_Cache then
         Args.Append
           (Project_Tools.Processes.Argument
              ("--memcached-server=file:" & Proof_Cache));
      end if;
      return Args;
   end Prove_Args;

   procedure Prove_Target
     (Gnatprove : String;
      Label     : String;
      Unit_Name : String;
      Mode      : String;
      Level     : String := "1")
   is
      Status : constant Integer :=
        Project_Tools.Processes.Run_Status
          (Label   => Label,
           Dir     => Project_Tools.Files.Join (Root, "common"),
           Program => Gnatprove,
           Args    => Prove_Args (Unit_Name, Mode, Level));
   begin
      if Status /= 0 then
         Tooling_Checks.Fail
           ("proof target " & Unit_Name & " failed in " & Mode & " mode");
      end if;
   end Prove_Target;

   procedure Run is
      procedure Run_Targets is new Proof_Targets (Prove_Target);
      Gnatprove : constant String := Project_Tools.Processes.Locate_Command ("gnatprove");
   begin
      if Gnatprove = "" then
         Tooling_Checks.Fail
           ("gnatprove command not found for proof checks; install it with `alr -n install gnatprove`");
      end if;

      if Use_Proof_Cache then
         Ada.Directories.Create_Path (Proof_Cache);
      end if;
      Run_Targets (Gnatprove);
      Ada.Text_IO.Put_Line ("proof checks passed");
   end Run;
end Proof_Checks;
