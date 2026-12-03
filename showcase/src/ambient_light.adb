with Ada.Exceptions;
with Ada.Strings.Fixed;
with Ada.Strings.Maps;
with Ada.Text_IO;

package body Ambient_Light is

   use Big_Reals;

   package Payload_Conversions is new Big_Reals.Float_Conversions (Long_Float);

   Minimum_Value : constant Valid_Big_Real :=
     Payload_Conversions.To_Big_Real (Long_Float'First);
   Maximum_Value : constant Valid_Big_Real :=
     Payload_Conversions.To_Big_Real (Long_Float'Last);

   function Parse_Value (Input : String) return Valid_Big_Real;
   function Read_Value (Path : String) return Valid_Big_Real;

   function Parse_Value (Input : String) return Valid_Big_Real is
      Text : constant String := Ada.Strings.Fixed.Trim (Input, Ada.Strings.Both);
      Checked : constant Long_Float := Long_Float'Value (Text);
      First : Positive := Text'First;
      Last : Natural := Ada.Strings.Fixed.Index (Text, Ada.Strings.Maps.To_Set ("eE"));
      Value : Valid_Big_Real := 0.0;
   begin
      if not Checked'Valid then
         raise Ada.Text_IO.Data_Error with "value must be finite";
      end if;

      --  Long_Float'Value also accepts based literals; this reader accepts only decimal numbers.
      for C of Text loop
         if C not in '0' .. '9' | '+' | '-' | '.' | 'e' | 'E' | '_' then
            raise Ada.Text_IO.Data_Error with "expected a decimal number";
         end if;
      end loop;

      if Text (First) in '+' | '-' then
         First := First + 1;
      end if;
      Last := (if Last = 0 then Text'Last else Last - 1);
      if First > Last
        or else Text (First) not in '0' .. '9'
        or else Text (Last) not in '0' .. '9'
      then
         raise Ada.Text_IO.Data_Error with "decimal mantissa must start and end with a digit";
      end if;

      --  This runtime requires a decimal point and misreads negative fractions between -1 and 0.
      if Ada.Strings.Fixed.Index (Text, ".") = 0 then
         Value := From_String (Text (First .. Last) & ".0" & Text (Last + 1 .. Text'Last));
      else
         Value := From_String (Text (First .. Text'Last));
      end if;
      if Text (Text'First) = '-' then
         Value := -Value;
      end if;

      if not In_Range (Value, Minimum_Value, Maximum_Value) then
         raise Ada.Text_IO.Data_Error with "value is outside the Long_Float range";
      end if;
      return Value;
   end Parse_Value;

   function Read_Value (Path : String) return Valid_Big_Real is
      File : Ada.Text_IO.File_Type;
   begin
      Ada.Text_IO.Open (File, Ada.Text_IO.In_File, Path);
      declare
         Value : constant Valid_Big_Real := Parse_Value (Ada.Text_IO.Get_Line (File));
      begin
         if not Ada.Text_IO.End_Of_File (File) then
            raise Ada.Text_IO.Data_Error with "expected one numeric line";
         end if;

         Ada.Text_IO.Close (File);
         return Value;
      end;
   exception
      when Error : others =>
         if Ada.Text_IO.Is_Open (File) then
            Ada.Text_IO.Close (File);
         end if;
         raise Ada.Text_IO.Data_Error with Path & ": " & Ada.Exceptions.Exception_Message (Error);
   end Read_Value;

   procedure Initialize (Device : in out Sensor) is
   begin
      if AmbientLight.Has_Publisher then
         raise Program_Error with "AmbientLight already has a publisher";
      end if;

      AmbientLight.Create_Publisher (Device.Publisher);
   end Initialize;

   procedure Poll
     (Device : in out Sensor;
      Device_Path : String := Default_Device_Path)
   is
   begin
      if not AmbientLight.Is_Created (Device.Publisher) then
         raise Program_Error with "ambient light sensor is not initialized";
      end if;

      declare
         Raw : constant Valid_Big_Real := Read_Value (Device_Path & "/in_illuminance_raw");
         Scale : constant Valid_Big_Real := Read_Value (Device_Path & "/in_illuminance_scale");
         Offset : constant Valid_Big_Real := Read_Value (Device_Path & "/in_illuminance_offset");
         Lux : Valid_Big_Real := 0.0;
         Message : Reading;
      begin
         if Scale <= 0.0 then
            raise Ada.Text_IO.Data_Error with Device_Path & ": scale must be positive";
         end if;

         Lux := (Raw + Offset) * Scale;
         if not In_Range (Lux, 0.0, Maximum_Value) then
            raise Ada.Text_IO.Data_Error with Device_Path & ": lux must be finite and nonnegative";
         end if;

         --  Keep the baseline exact so payload rounding cannot change the publication threshold.
         if Device.Initial_Reading
           or else abs (Lux - Device.Last_Published_Lux) > Device.Last_Published_Lux * 0.03
         then
            Message := (Lux => Payload_Conversions.From_Big_Real (Lux));
            if not Message.Lux'Valid or else Message.Lux < 0.0 then
               raise Ada.Text_IO.Data_Error with Device_Path & ": invalid lux payload";
            end if;
            AmbientLight.Publish (Device.Publisher, Message);
            Device.Last_Published_Lux := Lux;
            Device.Initial_Reading := False;
         end if;
      end;
   end Poll;

end Ambient_Light;
