with Ada.Command_Line;
with Ada.Exceptions;
with Ada.Real_Time; use Ada.Real_Time;
with Ada.Text_IO;
with Ambient_Light;
with Beacon;

procedure Ambient_Light_Sensor is
begin
   if Ada.Command_Line.Argument_Count > 1
     or else (Ada.Command_Line.Argument_Count = 1
              and then Ada.Command_Line.Argument (1)'Length = 0)
   then
      Ada.Text_IO.Put_Line
        (Ada.Text_IO.Standard_Error, "Usage: ambient_light_sensor [device-directory]");
      Ada.Command_Line.Set_Exit_Status (Ada.Command_Line.Failure);
      return;
   end if;

   declare
      Device_Path : constant String :=
        (if Ada.Command_Line.Argument_Count = 1 then Ada.Command_Line.Argument (1)
         else Ambient_Light.Default_Device_Path);
      Device : Ambient_Light.Sensor;
      Subscriber : aliased Ambient_Light.AmbientLight.Subscriber (Beacon.Reliable);
      Result : Ambient_Light.AmbientLight.Msg_Result;
      Next : Time;
   begin
      Ambient_Light.AmbientLight.Create_Subscriber (Subscriber);
      Ambient_Light.Initialize (Device);
      Next := Clock;

      loop
         Ambient_Light.Poll (Device, Device_Path);
         Ambient_Light.AmbientLight.Try_Receive (Subscriber, Result);
         if Result.Success then
            Ada.Text_IO.Put_Line ("AmbientLight:" & Result.Msg.Lux'Image & " lux");
            Ada.Text_IO.Flush;
         end if;

         Next := Next + Milliseconds (500);
         delay until Next;
      end loop;
   end;
exception
   when Error : others =>
      Ada.Text_IO.Put_Line
        (Ada.Text_IO.Standard_Error,
         "ambient_light_sensor: " & Ada.Exceptions.Exception_Message (Error));
      Ada.Command_Line.Set_Exit_Status (Ada.Command_Line.Failure);
end Ambient_Light_Sensor;
