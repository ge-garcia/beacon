with Ada.Command_Line;
with Ada.Text_IO; use Ada.Text_IO;
with Ambient_Light;
with Ambient_Light.Codecs;
with Beacon.Wire; use Beacon.Wire;

procedure Ambient_Light_Codec_Tests is

   package Codecs renames Ambient_Light.Codecs;

   pragma Compile_Time_Error
     (Codecs.Reading_Bytes /= 8, "a reading must occupy exactly eight bytes");

   Failures : Natural := 0;

   procedure Check (Condition : Boolean; Name : String);
   procedure Check (Condition : Boolean; Name : String) is
   begin
      if Condition then
         Put_Line ("  ok    " & Name);
      else
         Put_Line ("  FAIL  " & Name);
         Failures := Failures + 1;
      end if;
   end Check;

   --  Checks independent wire bytes, exact round trips, and shifted buffer bounds.
   procedure Check_Vector (Lux : Long_Float; Bytes : Byte_Array; Name : String);
   procedure Check_Vector (Lux : Long_Float; Bytes : Byte_Array; Name : String) is
      Buffer : Byte_Array (5 .. 16) := [others => 16#FF#];
      Last   : Natural;
      Msg    : Ambient_Light.Reading;
      Valid  : Boolean;
   begin
      Codecs.Serialize_Reading ((Lux => Lux), Buffer, Last);
      Check (Last = 12 and then Buffer (5 .. 12) = Bytes,
             Name & " serializes as big-endian binary64");
      Check ((for all Index in 13 .. Buffer'Last => Buffer (Index) = 0),
             Name & " clears the unused buffer");

      Codecs.Deserialize_Reading (Bytes, Msg, Valid);
      Check (Valid and then Msg.Lux = Lux, Name & " decodes exactly");
      Codecs.Deserialize_Reading (Buffer (5 .. Last), Msg, Valid);
      Check (Valid and then Msg.Lux = Lux, Name & " round trips at a shifted index");
   end Check_Vector;

   --  Checks that invalid input clears both the validity flag and the output value.
   procedure Check_Rejected (Bytes : Byte_Array; Name : String);
   procedure Check_Rejected (Bytes : Byte_Array; Name : String) is
      Msg   : Ambient_Light.Reading := (Lux => 123.0);
      Valid : Boolean := True;
   begin
      Codecs.Deserialize_Reading (Bytes, Msg, Valid);
      Check (not Valid and then Msg.Lux = 0.0, Name);
   end Check_Rejected;

begin
   Put_Line ("Ambient_Light.Codecs tests");
   Check_Vector (0.0, [0, 0, 0, 0, 0, 0, 0, 0], "zero");
   Check_Vector (0.5, [16#3F#, 16#E0#, 0, 0, 0, 0, 0, 0], "one half");
   Check_Vector (1.0, [16#3F#, 16#F0#, 0, 0, 0, 0, 0, 0], "one");
   Check_Vector (42.5, [16#40#, 16#45#, 16#40#, 0, 0, 0, 0, 0], "fractional lux");
   Check_Vector (100.0, [16#40#, 16#59#, 0, 0, 0, 0, 0, 0], "one hundred");
   Check_Vector (2.0 ** (-1022), [0, 16#10#, 0, 0, 0, 0, 0, 0], "least normal value");
   Check_Vector (2.0 ** (-1074), [0, 0, 0, 0, 0, 0, 0, 1], "least subnormal value");
   Check_Vector
     (Long_Float'Last,
      [16#7F#, 16#EF#, 16#FF#, 16#FF#, 16#FF#, 16#FF#, 16#FF#, 16#FF#],
      "greatest finite value");

   declare
      Buffer : Byte_Array (1 .. 8) := [others => 16#FF#];
      Last   : Natural;
   begin
      Codecs.Serialize_Reading ((Lux => 1.0), Buffer, Last);
      Check (Last = Buffer'Last
             and then Buffer = [16#3F#, 16#F0#, 0, 0, 0, 0, 0, 0],
             "serialization accepts an exact-sized buffer");
   end;

   declare
      Buffer : constant Byte_Array (11 .. 26) := [others => 0];
   begin
      for Length in 0 .. 9 loop
         if Length /= Codecs.Reading_Bytes then
            Check_Rejected (Buffer (11 .. 10 + Length),
                            "wrong length" & Length'Image & " is rejected");
         end if;
      end loop;
      Check_Rejected (Buffer, "a doubled payload is rejected");
   end;

   Check_Rejected
     ([16#7F#, 16#F0#, 0, 0, 0, 0, 0, 0], "positive infinity is rejected");
   Check_Rejected
     ([16#FF#, 16#F0#, 0, 0, 0, 0, 0, 0], "negative infinity is rejected");
   Check_Rejected
     ([16#7F#, 16#F8#, 0, 0, 0, 0, 0, 0], "quiet NaN is rejected");
   Check_Rejected
     ([16#7F#, 16#F0#, 0, 0, 0, 0, 0, 1], "signaling NaN is rejected");
   Check_Rejected
     ([16#FF#, 16#F8#, 0, 0, 0, 0, 0, 1], "negative NaN is rejected");
   Check_Rejected
     ([16#BF#, 16#F0#, 0, 0, 0, 0, 0, 0], "negative lux is rejected");
   Check_Rejected
     ([16#80#, 0, 0, 0, 0, 0, 0, 1], "negative subnormal lux is rejected");
   Check_Rejected
     ([16#FF#, 16#EF#, 16#FF#, 16#FF#, 16#FF#, 16#FF#, 16#FF#, 16#FF#],
      "greatest negative finite value is rejected");

   if Failures = 0 then
      Put_Line ("ambient_light_codec_tests ok");
   else
      Ada.Command_Line.Set_Exit_Status (Ada.Command_Line.Failure);
   end if;
end Ambient_Light_Codec_Tests;
