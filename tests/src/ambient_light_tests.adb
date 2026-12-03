with Ada.Command_Line;
with Ada.Directories;
with Ada.IO_Exceptions;
with Ada.Text_IO; use Ada.Text_IO;
with Ambient_Light;
with Beacon;

procedure Ambient_Light_Tests is

   package Topic renames Ambient_Light.AmbientLight;

   Fixture_Path    : constant String := "obj/ambient_light_test_device";
   Device          : Ambient_Light.Sensor;
   Sub             : aliased Topic.Subscriber (Beacon.Reliable);
   Failures        : Natural := 0;
   Fixture_Created : Boolean := False;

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

   procedure Set_Attribute (Attribute, Value : String);
   procedure Set_Attribute (Attribute, Value : String) is
      File : File_Type;
   begin
      Create (File, Out_File, Fixture_Path & "/in_illuminance_" & Attribute);
      Put_Line (File, Value);
      Close (File);
   exception
      when others =>
         if Is_Open (File) then
            Close (File);
         end if;
         raise;
   end Set_Attribute;

   procedure Set_Reading (Raw : String; Scale : String := "1"; Offset : String := "0");
   procedure Set_Reading (Raw : String; Scale : String := "1"; Offset : String := "0") is
   begin
      Set_Attribute ("raw", Raw);
      Set_Attribute ("scale", Scale);
      Set_Attribute ("offset", Offset);
   end Set_Reading;

   procedure Check_Poll (Published : Boolean; Name : String; Lux : Long_Float := 0.0);
   procedure Check_Poll (Published : Boolean; Name : String; Lux : Long_Float := 0.0) is
      Result : Topic.Msg_Result;
   begin
      Ambient_Light.Poll (Device, Fixture_Path);
      Topic.Try_Receive (Sub, Result);
      Check (Result.Success = Published
             and then (not Published or else abs (Result.Msg.Lux - Lux) < 1.0E-9)
             and then Topic.Pending (Sub) = 0,
             Name);
   end Check_Poll;

   procedure Check_Rejected (Name : String);
   procedure Check_Rejected (Name : String) is
      Rejected : Boolean := False;
      Result   : Topic.Msg_Result;
   begin
      begin
         Ambient_Light.Poll (Device, Fixture_Path);
      exception
         when Constraint_Error | Ada.IO_Exceptions.Data_Error | Ada.IO_Exceptions.End_Error
            | Ada.IO_Exceptions.Name_Error | Ada.IO_Exceptions.Use_Error =>
            Rejected := True;
      end;
      Topic.Try_Receive (Sub, Result);
      Check (Rejected and then not Result.Success, Name);
   end Check_Rejected;

   procedure Remove_Fixture;
   procedure Remove_Fixture is
      procedure Remove_Attribute (Attribute : String);
      procedure Remove_Attribute (Attribute : String) is
         Path : constant String := Fixture_Path & "/in_illuminance_" & Attribute;
      begin
         if Ada.Directories.Exists (Path) then
            Ada.Directories.Delete_File (Path);
         end if;
      end Remove_Attribute;
   begin
      Remove_Attribute ("raw");
      Remove_Attribute ("scale");
      Remove_Attribute ("offset");
      Ada.Directories.Delete_Directory (Fixture_Path);
      Fixture_Created := False;
   end Remove_Fixture;

begin
   --  Refuse an existing path so the test cannot overwrite unrelated files.
   Ada.Directories.Create_Directory (Fixture_Path);
   Fixture_Created := True;
   Topic.Create_Subscriber (Sub);
   Ambient_Light.Initialize (Device);

   Set_Reading ("invalid");
   Check_Rejected ("invalid first reading does not publish");
   Set_Reading ("40.5", "2.5", "-0.5");
   Check_Poll (True, "first reading publishes calibrated lux", 100.0);
   Check_Poll (False, "unchanged reading is suppressed");
   Set_Reading (" +40.5 ", " +2.5 ", " -0.5 ");
   Check_Poll (False, "whitespace does not change the calibrated reading");
   Set_Reading ("405e-1", "25e-1", "-5e-1");
   Check_Poll (False, "decimal exponents do not change the calibrated reading");

   Set_Reading ("103");
   Check_Poll (False, "exact positive three percent is suppressed");
   Set_Reading ("97");
   Check_Poll (False, "exact negative three percent is suppressed");
   Set_Reading ("102");
   Check_Poll (False, "small increase is suppressed");
   Set_Reading ("104");
   Check_Poll (True, "small increases accumulate from the last publication", 104.0);
   Set_Reading ("102");
   Check_Poll (False, "small decrease is suppressed");
   Set_Reading ("100");
   Check_Poll (True, "small decreases accumulate from the last publication", 100.0);

   Set_Reading ("0.5");
   Check_Poll (True, "a fractional baseline publishes", 0.5);
   Set_Reading ("0.515");
   Check_Poll (False, "fractional positive three percent is suppressed");
   Set_Reading ("0.485");
   Check_Poll (False, "fractional negative three percent is suppressed");
   Set_Reading ("0.515001");
   Check_Poll (True, "an increase just above three percent publishes", 0.515001);
   Set_Reading ("0.4995");
   Check_Poll (True, "a decrease just above three percent publishes", 0.4995);

   Set_Reading ("1.9");
   Check_Poll (True, "a decimal baseline publishes", 1.9);
   Set_Reading ("1.957");
   Check_Poll (False, "decimal positive three percent is suppressed without rounding error");
   Set_Reading ("1.957000000000001");
   Check_Poll (True, "an increase just beyond the decimal boundary publishes", 1.957000000000001);
   Set_Reading ("6.9");
   Check_Poll (True, "another decimal baseline publishes", 6.9);
   Set_Reading ("6.693");
   Check_Poll (False, "decimal negative three percent is suppressed without rounding error");
   Set_Reading ("6.692999999999999");
   Check_Poll (True, "a decrease just beyond the decimal boundary publishes", 6.692999999999999);

   Set_Reading ("19", "0.1");
   Check_Poll (True, "decimal calibration produces the baseline", 1.9);
   Set_Reading ("19.57", "0.1");
   Check_Poll (False, "calibration preserves an exact positive three percent boundary");
   Set_Reading ("19", "0.097");
   Check_Poll (False, "calibration preserves an exact negative three percent boundary");

   Set_Reading ("0");
   Check_Poll (True, "a decrease to zero publishes", 0.0);
   Check_Poll (False, "repeated zero is suppressed");
   Set_Reading ("0.001");
   Check_Poll (True, "any positive change from zero publishes", 0.001);

   Set_Reading ("10");
   Check_Poll (True, "a large increase publishes", 10.0);
   Set_Attribute ("scale", "1.1");
   Check_Poll (True, "a scale change affects the next reading", 11.0);
   Set_Attribute ("offset", "1");
   Check_Poll (True, "an offset change affects the next reading", 12.1);
   Set_Reading ("100");
   Check_Poll (True, "a new baseline publishes", 100.0);

   Set_Reading ("invalid");
   Check_Rejected ("malformed raw value is rejected");
   Set_Reading ("200", "invalid");
   Check_Rejected ("malformed scale is rejected");
   Set_Reading ("200", "1", "invalid");
   Check_Rejected ("malformed offset is rejected");
   Set_Reading ("200", "0");
   Check_Rejected ("zero scale is rejected");
   Set_Reading ("200", "-1");
   Check_Rejected ("negative scale is rejected");
   Set_Reading ("1", "1", "-2");
   Check_Rejected ("negative illuminance is rejected");
   Set_Reading ("NaN");
   Check_Rejected ("nonfinite raw value is rejected");
   Set_Reading ("1.0E999");
   Check_Rejected ("out-of-range raw value is rejected");
   Set_Reading ("1.0E308", "10");
   Check_Rejected ("overflow in lux conversion is rejected");
   Set_Reading ("200");
   Set_Attribute ("raw", "");
   Check_Rejected ("empty raw file is rejected");
   Set_Reading ("200");
   Ada.Directories.Delete_File (Fixture_Path & "/in_illuminance_offset");
   Check_Rejected ("missing offset file is rejected");
   Set_Reading ("102");
   Check_Poll (False, "failed reads do not replace the publication baseline");
   Set_Reading ("104");
   Check_Poll (True, "publication resumes after failed reads", 104.0);

   Check (Topic.Dropped (Sub) = 0, "no messages were dropped");
   Remove_Fixture;

   if Failures = 0 then
      Put_Line ("ambient_light_tests ok");
   else
      Ada.Command_Line.Set_Exit_Status (Ada.Command_Line.Failure);
   end if;
exception
   when others =>
      if Fixture_Created then
         Remove_Fixture;
      end if;
      raise;
end Ambient_Light_Tests;
