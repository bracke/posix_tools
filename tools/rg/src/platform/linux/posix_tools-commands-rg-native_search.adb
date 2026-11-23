with Interfaces.C;
with System.Storage_Elements;

package body Posix_Tools.Commands.Rg.Native_Search is
   function C_Memchr
     (Block : System.Address;
      Value : Interfaces.C.int;
      Size  : Interfaces.C.size_t) return System.Address
     with Import, Convention => C, External_Name => "memchr";

   function C_Memmem
     (Block       : System.Address;
      Block_Size  : Interfaces.C.size_t;
      Needle      : System.Address;
      Needle_Size : Interfaces.C.size_t) return System.Address
     with Import, Convention => C, External_Name => "memmem";

   function C_Memrchr
     (Block : System.Address;
      Value : Interfaces.C.int;
      Size  : Interfaces.C.size_t) return System.Address
     with Import, Convention => C, External_Name => "memrchr";

   function Find
     (Block         : System.Address;
      Block_Size    : Natural;
      Needle        : System.Address;
      Needle_Size   : Natural;
      Anchor_Value  : Character;
      Anchor_Offset : Natural) return System.Address
   is
      use type System.Address;
      use System.Storage_Elements;
      Candidate_Count : constant Natural :=
        (if Needle_Size > Block_Size then 0 else Block_Size - Needle_Size + 1);
      Anchor : System.Address;
   begin
      if Needle_Size = 0 then
         return Block;
      elsif Candidate_Count = 0 or else Anchor_Offset >= Needle_Size then
         return System.Null_Address;
      end if;

      Anchor := C_Memchr
        (Block + Storage_Offset (Anchor_Offset),
         Interfaces.C.int (Character'Pos (Anchor_Value)),
         Interfaces.C.size_t (Candidate_Count));
      if Anchor = System.Null_Address then
         return System.Null_Address;
      elsif Needle_Size = 1 then
         return Anchor;
      end if;

      return C_Memmem
        (Block,
         Interfaces.C.size_t (Block_Size),
         Needle,
         Interfaces.C.size_t (Needle_Size));
   end Find;

   function Find_Last
     (Block      : System.Address;
      Block_Size : Natural;
      Value      : Character) return System.Address is
     (if Block_Size = 0
      then System.Null_Address
      else C_Memrchr
        (Block,
         Interfaces.C.int (Character'Pos (Value)),
         Interfaces.C.size_t (Block_Size)));

   function Contains_ASCII_Run
     (Block       : System.Address;
      Block_Size  : Natural;
      Low         : Character;
      High        : Character;
      Minimum     : Positive) return Boolean
   is
      type Byte_Array is array (Natural range <>) of Character;
      Bytes : Byte_Array (0 .. Block_Size - 1);
      for Bytes'Address use Block;
      pragma Import (Ada, Bytes);
      Run : Natural := 0;
   begin
      if Block_Size < Minimum then
         return False;
      end if;
      for Value of Bytes loop
         if Value in Low .. High then
            Run := Run + 1;
            if Run >= Minimum then
               return True;
            end if;
         else
            Run := 0;
         end if;
      end loop;
      return False;
   end Contains_ASCII_Run;

end Posix_Tools.Commands.Rg.Native_Search;
