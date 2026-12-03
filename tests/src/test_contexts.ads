with Ada.Calendar;
with Ada.Streams;
with Ada.Strings.Unbounded;
with Posix_Tools.Accounts;
with Posix_Tools.Arguments;
with Posix_Tools.Commands.Contexts;
with Posix_Tools.Host_Adapters.Host;
with Posix_Tools.Numbers;
with Posix_Tools.Process_Results;
private with Ada.Containers.Vectors;

package Test_Contexts is
   type Capturing_Context is new Posix_Tools.Commands.Contexts.Context with private;

   procedure Initialize
     (Self         : in out Capturing_Context;
      Command_Name : String;
      Arguments    : Posix_Tools.Arguments.Vector);

   overriding procedure Put (Self : in out Capturing_Context; Text : String);
   overriding procedure Put_Bytes
     (Self   : in out Capturing_Context;
      Buffer : Ada.Streams.Stream_Element_Array;
      Last   : Ada.Streams.Stream_Element_Offset);
   overriding procedure Put_Error (Self : in out Capturing_Context; Text : String);
   overriding procedure Put_Line (Self : in out Capturing_Context; Text : String);
   overriding procedure Put_Error_Line (Self : in out Capturing_Context; Text : String);
   overriding procedure Read_Standard_Input
     (Self   : in out Capturing_Context;
      Buffer : out Ada.Streams.Stream_Element_Array;
      Last   : out Ada.Streams.Stream_Element_Offset);
   overriding function Try_Read_Standard_Input
     (Self   : in out Capturing_Context;
      Buffer : out Ada.Streams.Stream_Element_Array;
      Last   : out Ada.Streams.Stream_Element_Offset) return Boolean;
   overriding function Environment_Pairs
     (Self : Capturing_Context) return Posix_Tools.Arguments.Vector;
   overriding function Environment_Defined (Self : Capturing_Context; Name : String) return Boolean;
   overriding function Environment_Value (Self : Capturing_Context; Name : String) return String;
   overriding function Default_Locale (Self : Capturing_Context) return String;
   overriding function Physical_Current_Directory (Self : Capturing_Context) return String;
   overriding function Try_Physical_Current_Directory
     (Self : Capturing_Context;
      Path : out String;
      Last : out Natural) return Boolean;
   overriding function Path_Names_Current_Directory (Self : Capturing_Context; Path : String) return Boolean;
   overriding function Standard_Input_Is_Terminal (Self : Capturing_Context) return Boolean;
   overriding function Standard_Input_Terminal_Name (Self : Capturing_Context) return String;
   overriding function Standard_Output_Is_Terminal (Self : Capturing_Context) return Boolean;
   overriding function Standard_Error_Is_Terminal (Self : Capturing_Context) return Boolean;
   overriding function Current_System_Name (Self : Capturing_Context) return String;
   overriding function Current_Node_Name (Self : Capturing_Context) return String;
   overriding function Current_Release_Name (Self : Capturing_Context) return String;
   overriding function Current_Version_Name (Self : Capturing_Context) return String;
   overriding function Current_Machine_Name (Self : Capturing_Context) return String;
   overriding function Current_Login_Name (Self : Capturing_Context) return String;
   overriding function Set_Node_Name (Self : in out Capturing_Context; Name : String) return Boolean;
   overriding function Current_User_Id
     (Self : Capturing_Context;
      User_Id : out Posix_Tools.Accounts.Id) return Boolean;
   overriding function Current_Group_Id
     (Self : Capturing_Context;
      Group_Id : out Posix_Tools.Accounts.Id) return Boolean;
   overriding function Current_Supplementary_Group_Ids
     (Self   : Capturing_Context;
      Groups : out Posix_Tools.Host_Adapters.Host.Group_Id_List;
      Last   : out Natural) return Boolean;
   overriding function Current_Group_Ids
     (Self   : Capturing_Context;
      Groups : out Posix_Tools.Host_Adapters.Host.Group_Id_List;
      Last   : out Natural) return Boolean;
   overriding function User_Group_Ids
     (Self      : Capturing_Context;
      User_Name : String;
      Groups    : out Posix_Tools.Host_Adapters.Host.Group_Id_List;
      Last      : out Natural) return Boolean;
   overriding function User_Name_For_Id
     (Self : Capturing_Context;
      User_Id : Posix_Tools.Accounts.Id) return String;
   overriding function Group_Name_For_Id
     (Self : Capturing_Context;
      Group_Id : Posix_Tools.Accounts.Id) return String;
   overriding function User_Id_For_Name
     (Self : Capturing_Context;
      Name : String;
      User_Id : out Posix_Tools.Accounts.Id) return Boolean;
   overriding function Group_Id_For_Name
     (Self : Capturing_Context;
      Name : String;
      Group_Id : out Posix_Tools.Accounts.Id) return Boolean;
   overriding function Tail_Follow_Poll_Limit (Self : Capturing_Context) return Natural;
   overriding procedure Tail_Follow_Wait (Self : in out Capturing_Context);
   overriding function Tail_Max_Spill_Bytes (Self : Capturing_Context) return Posix_Tools.Numbers.Count;
   overriding function Tail_Memory_Threshold (Self : Capturing_Context) return Posix_Tools.Numbers.Count;
   overriding function Sort_Memory_Threshold (Self : Capturing_Context) return Posix_Tools.Numbers.Count;
   overriding function Set_System_Date_Time
     (Self : in out Capturing_Context;
      Time : Ada.Calendar.Time) return Boolean;
   overriding function Execute_Utility
     (Self      : in out Capturing_Context;
      Utility   : String;
      Arguments : Posix_Tools.Arguments.Vector) return Posix_Tools.Process_Results.Outcome;

   overriding function Execute_Utility
     (Self        : in out Capturing_Context;
      Utility     : String;
      Arguments   : Posix_Tools.Arguments.Vector;
      Exit_Status : out Integer) return Boolean;
   overriding function Execute_Utility_With_Environment
     (Self        : in out Capturing_Context;
      Utility     : String;
      Arguments   : Posix_Tools.Arguments.Vector;
      Environment : Posix_Tools.Arguments.Vector;
      Exit_Status : out Integer) return Boolean;
   overriding function Execute_Utility_With_Nice_Adjustment
     (Self        : in out Capturing_Context;
      Utility     : String;
      Arguments   : Posix_Tools.Arguments.Vector;
      Adjustment  : Integer;
      Exit_Status : out Integer) return Boolean;
   overriding function Execute_Utility_With_Timeout
     (Self        : in out Capturing_Context;
      Utility     : String;
      Arguments   : Posix_Tools.Arguments.Vector;
      Timeout_Ms  : Natural;
      Exit_Status : out Integer;
      Timed_Out   : out Boolean) return Boolean;
   overriding function Execute_Utility_With_Redirected_Output
     (Self            : in out Capturing_Context;
      Utility         : String;
      Arguments       : Posix_Tools.Arguments.Vector;
      Output_Path     : String;
      Redirect_Output : Boolean;
      Redirect_Error  : Boolean;
      Exit_Status     : out Integer) return Boolean;

   procedure Set_Environment_Value (Self : in out Capturing_Context; Name, Value : String);
   procedure Set_Locale (Self : in out Capturing_Context; Value : String);
   procedure Set_Logical_Pwd_Matches_Current_Directory (Self : in out Capturing_Context; Value : Boolean);
   procedure Set_Physical_Current_Directory (Self : in out Capturing_Context; Value : String);
   procedure Set_Standard_Input (Self : in out Capturing_Context; Value : String);
   procedure Set_Standard_Input_Read_Limit
     (Self : in out Capturing_Context;
      Byte_Count : Natural);
   procedure Set_Standard_Input_Failure_After (Self : in out Capturing_Context; Byte_Count : Natural);
   procedure Set_Standard_Input_Failure_Once_After
     (Self : in out Capturing_Context;
      Byte_Count : Natural);
   procedure Set_Standard_Input_Is_Terminal (Self : in out Capturing_Context; Value : Boolean);
   procedure Set_Standard_Output_Is_Terminal (Self : in out Capturing_Context; Value : Boolean);
   procedure Set_Standard_Error_Is_Terminal (Self : in out Capturing_Context; Value : Boolean);
   procedure Set_Node_Name_Allowed (Self : in out Capturing_Context; Value : Boolean);
   procedure Set_Current_User_Available (Self : in out Capturing_Context; Value : Boolean);
   procedure Set_Current_Group_Available (Self : in out Capturing_Context; Value : Boolean);
   function Node_Name_Set_Called (Self : Capturing_Context) return Boolean;
   function Captured_Node_Name (Self : Capturing_Context) return String;
   function Redirected_Output_Path (Self : Capturing_Context) return String;
   function Redirected_Output_Enabled (Self : Capturing_Context) return Boolean;
   function Redirected_Error_Enabled (Self : Capturing_Context) return Boolean;
   function Nice_Adjustment (Self : Capturing_Context) return Integer;
   procedure Set_Output_Failure_After (Self : in out Capturing_Context; Byte_Count : Natural);
   procedure Set_Output_Exception (Self : in out Capturing_Context);
   procedure Set_Tail_Follow_Append
     (Self       : in out Capturing_Context;
      Path       : String;
      After_Wait : Natural;
      Text       : String);
   procedure Add_Tail_Follow_Append
     (Self       : in out Capturing_Context;
      Path       : String;
      After_Wait : Natural;
      Text       : String);
   procedure Set_Tail_Follow_Replace
     (Self       : in out Capturing_Context;
      Path       : String;
      After_Wait : Natural;
      Text       : String);
   procedure Set_Tail_Follow_Rewrite
     (Self       : in out Capturing_Context;
      Path       : String;
      After_Wait : Natural;
      Text       : String);
   procedure Set_Tail_Follow_Rename_And_Append
     (Self       : in out Capturing_Context;
      Path       : String;
      After_Wait : Natural;
      Text       : String);
   procedure Set_Tail_Follow_Delete
     (Self       : in out Capturing_Context;
      Path       : String;
      After_Wait : Natural);
   procedure Set_Tail_Follow_Poll_Limit (Self : in out Capturing_Context; Value : Natural);
   procedure Set_Tail_Resource_Limits
     (Self             : in out Capturing_Context;
      Memory_Threshold : Posix_Tools.Numbers.Count;
      Max_Spill_Bytes  : Posix_Tools.Numbers.Count);
   procedure Set_Sort_Memory_Threshold
     (Self  : in out Capturing_Context;
      Value : Posix_Tools.Numbers.Count);
   procedure Set_Date_Set_Allowed (Self : in out Capturing_Context; Value : Boolean);
   function Date_Set_Called (Self : Capturing_Context) return Boolean;

   function Output (Self : Capturing_Context) return String;
   function Error_Output (Self : Capturing_Context) return String;

private
   type Tail_Follow_Action is
     (Append_To_Tail_File,
      Replace_Tail_File,
      Rewrite_Tail_File,
      Rename_And_Append_Tail_File,
      Delete_Tail_File);

   type Tail_Follow_Event is record
      Path       : Ada.Strings.Unbounded.Unbounded_String;
      Text       : Ada.Strings.Unbounded.Unbounded_String;
      After_Wait : Natural := 0;
      Action     : Tail_Follow_Action := Append_To_Tail_File;
      Done       : Boolean := False;
   end record;

   package Tail_Follow_Event_Vectors is new Ada.Containers.Vectors
     (Index_Type   => Positive,
      Element_Type => Tail_Follow_Event);

   type Capturing_Context is new Posix_Tools.Commands.Contexts.Context with record
      Out_Text : Ada.Strings.Unbounded.Unbounded_String;
      Err_Text : Ada.Strings.Unbounded.Unbounded_String;
      Pwd_Text : Ada.Strings.Unbounded.Unbounded_String;
      Locale_Text : Ada.Strings.Unbounded.Unbounded_String;
      Env_Vars : Posix_Tools.Arguments.Vector;
      Physical_Text : Ada.Strings.Unbounded.Unbounded_String;
      Input_Text : Ada.Strings.Unbounded.Unbounded_String;
      Input_Position : Natural := 1;
      Input_Read_Limit : Natural := Natural'Last;
      Input_Failure_Enabled : Boolean := False;
      Input_Failure_Limit : Natural := 0;
      Input_Failures_Remaining : Natural := 0;
      Input_Is_Terminal : Boolean := False;
      Input_Terminal_Name : Ada.Strings.Unbounded.Unbounded_String;
      Output_Is_Terminal : Boolean := False;
      Error_Is_Terminal : Boolean := False;
      Node_Name_Text : Ada.Strings.Unbounded.Unbounded_String;
      Node_Name_Set_Allowed : Boolean := False;
      Node_Name_Set_Done : Boolean := False;
      User_Id_Available : Boolean := True;
      Group_Id_Available : Boolean := True;
      Redirect_Path : Ada.Strings.Unbounded.Unbounded_String;
      Redirect_Output : Boolean := False;
      Redirect_Error : Boolean := False;
      Last_Nice_Adjustment : Integer := 0;
      Logical_Pwd_Matches : Boolean := True;
      Output_Failure_Enabled : Boolean := False;
      Output_Failure_Limit : Natural := 0;
      Output_Exception_Enabled : Boolean := False;
      Tail_Follow_Limit : Natural := 0;
      Tail_Follow_Waits : Natural := 0;
      Tail_Follow_Events : Tail_Follow_Event_Vectors.Vector;
      Tail_Memory_Bytes : Posix_Tools.Numbers.Count := Posix_Tools.Numbers.Count (16 * 1024 * 1024);
      Tail_Spill_Bytes : Posix_Tools.Numbers.Count := Posix_Tools.Numbers.Count (1024 * 1024 * 1024);
      Sort_Memory_Bytes : Posix_Tools.Numbers.Count := Posix_Tools.Numbers.Count (16 * 1024 * 1024);
      Date_Set_Allowed : Boolean := False;
      Date_Set_Done : Boolean := False;
   end record;
end Test_Contexts;
