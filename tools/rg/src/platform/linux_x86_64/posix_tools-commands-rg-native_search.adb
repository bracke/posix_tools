with Interfaces;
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

   type Byte_Vector is array (Natural range 0 .. 15) of Interfaces.Integer_8;
   for Byte_Vector'Alignment use 16;
   pragma Machine_Attribute (Byte_Vector, "vector_type");
   pragma Machine_Attribute (Byte_Vector, "may_alias");

   function Compare_Greater (Left, Right : Byte_Vector) return Byte_Vector
     with Import, Convention => Intrinsic, External_Name => "__builtin_ia32_pcmpgtb128";

   function Move_Mask (Value : Byte_Vector) return Interfaces.C.int
     with Import, Convention => Intrinsic, External_Name => "__builtin_ia32_pmovmskb128";

   Digit_Lower_Bound : constant Byte_Vector := [others => Interfaces.Integer_8 (Character'Pos ('0') - 1)];
   Digit_Upper_Bound : constant Byte_Vector := [others => Interfaces.Integer_8 (Character'Pos ('9') + 1)];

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
      pragma Suppress (All_Checks);
      use type Interfaces.Unsigned_32;
      use System.Storage_Elements;

      type Byte_Array is array (Natural range <>) of Character;
      Bytes : Byte_Array (0 .. Block_Size - 1);
      for Bytes'Address use Block;
      pragma Import (Ada, Bytes);

      subtype Mask_Type is Interfaces.Unsigned_32;
      Offset    : Natural := 0;
      Run       : Natural := 0;

      function In_Range (Value : Character) return Boolean is
        (Value in Low .. High);

      procedure Consume (Value : Character; Found : out Boolean) is
      begin
         if In_Range (Value) then
            Run := Run + 1;
            Found := Run >= Minimum;
         else
            Run := 0;
            Found := False;
         end if;
      end Consume;
   begin
      if Block_Size < Minimum then
         return False;
      end if;

      --  The common decimal class has compile-time vectors, avoiding a
      --  per-call broadcast. Other ranges retain the exact scalar fallback.
      if Low /= '0' or else High /= '9' or else Minimum > 3 then
         for Value of Bytes loop
            declare
               Found : Boolean;
            begin
               Consume (Value, Found);
               if Found then
                  return True;
               end if;
            end;
         end loop;
         return False;
      end if;

      while Offset < Block_Size
        and then To_Integer (Block + Storage_Offset (Offset)) mod 16 /= 0
      loop
         declare
            Found : Boolean;
         begin
            Consume (Bytes (Offset), Found);
            if Found then
               return True;
            end if;
         end;
         Offset := Offset + 1;
      end loop;

      while Block_Size - Offset >= 16 loop
            declare
               Values : Byte_Vector;
               for Values'Address use Block + Storage_Offset (Offset);
               pragma Import (Ada, Values);
               Lower : constant Interfaces.C.int :=
                 Move_Mask (Compare_Greater (Values, Digit_Lower_Bound));
               Upper : constant Interfaces.C.int :=
                 Move_Mask (Compare_Greater (Digit_Upper_Bound, Values));
               Mask  : constant Mask_Type := Mask_Type (Lower) and Mask_Type (Upper);
            begin
               if (Minimum = 1 and then Mask /= 0)
                 or else (Minimum = 2 and then Run = 1 and then (Mask and 1) = 1)
                 or else (Minimum = 3 and then Run = 1 and then (Mask and 3) = 3)
                 or else (Minimum = 3 and then Run = 2 and then (Mask and 1) = 1)
                 or else
                   (case Minimum is
                       when 1 => Mask,
                       when 2 => Mask and Interfaces.Shift_Right (Mask, 1),
                       when others =>
                         Mask
                         and Interfaces.Shift_Right (Mask, 1)
                         and Interfaces.Shift_Right (Mask, 2)) /= 0
               then
                  return True;
               elsif Minimum = 3 and then (Mask and 16#C000#) = 16#C000# then
                  Run := 2;
               elsif Minimum >= 2 and then (Mask and 16#8000#) /= 0 then
                  Run := 1;
               else
                  Run := 0;
               end if;
            end;
            Offset := Offset + 16;
      end loop;

      while Offset < Block_Size loop
         declare
            Found : Boolean;
         begin
            Consume (Bytes (Offset), Found);
            if Found then
               return True;
            end if;
         end;
         Offset := Offset + 1;
      end loop;
      return False;
   end Contains_ASCII_Run;

end Posix_Tools.Commands.Rg.Native_Search;
