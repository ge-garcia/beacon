with Ada.Unchecked_Conversion;
with Interfaces;
with System;

package body Ambient_Light.Codecs is

   use type Interfaces.IEEE_Float_64;

   --  Design rule 6: the record fixes the payload size and byte order on both devices.
   type Wire_Reading is record
      Lux : Interfaces.IEEE_Float_64;
   end record
     with Size                 => Reading_Bytes * 8,
          Bit_Order            => System.High_Order_First,
          Scalar_Storage_Order => System.High_Order_First;

   for Wire_Reading use record
      Lux at 0 range 0 .. 63;
   end record;

   subtype Payload is Beacon.Wire.Byte_Array (1 .. Reading_Bytes);
   function To_Bytes is new Ada.Unchecked_Conversion (Wire_Reading, Payload);
   function To_Reading is new Ada.Unchecked_Conversion (Payload, Wire_Reading);

   procedure Serialize_Reading
     (Msg    : Reading;
      Buffer : out Beacon.Wire.Byte_Array;
      Last   : out Natural)
   is
      Value : Wire_Reading;
   begin
      if not Msg.Lux'Valid or else Msg.Lux < 0.0 then
         raise Constraint_Error with "lux must be finite and nonnegative";
      end if;
      Value := (Lux => Interfaces.IEEE_Float_64 (Msg.Lux));
      if not Value.Lux'Valid then
         raise Constraint_Error with "lux is outside the binary64 range";
      end if;

      Buffer := [others => 0];
      Last := Buffer'First + Reading_Bytes - 1;
      Buffer (Buffer'First .. Last) := To_Bytes (Value);
   end Serialize_Reading;

   procedure Deserialize_Reading
     (Buffer : Beacon.Wire.Byte_Array;
      Msg    : out Reading;
      Valid  : out Boolean)
   is
   begin
      Msg := (Lux => 0.0);
      Valid := False;
      if Buffer'Length /= Reading_Bytes then
         return;
      end if;

      declare
         Value : constant Wire_Reading := To_Reading (Buffer);
      begin
         if Value.Lux'Valid and then Value.Lux >= 0.0 then
            declare
               Lux : constant Long_Float := Long_Float (Value.Lux);
            begin
               if Lux'Valid then
                  Msg := (Lux => Lux);
                  Valid := True;
               end if;
            end;
         end if;
      end;
   exception
      when Constraint_Error =>
         Msg := (Lux => 0.0);
         Valid := False;
   end Deserialize_Reading;

end Ambient_Light.Codecs;
