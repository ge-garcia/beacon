package body Ambient_Light.Network is

   procedure Open
     (T     : in out Beacon.Transport.UDP.UDP_Transport;
      Group : String;
      Port  : GNAT.Sockets.Port_Type)
   is
      use type GNAT.Sockets.Family_Type;
      use type GNAT.Sockets.Port_Type;

      Address : constant GNAT.Sockets.Inet_Addr_Type := GNAT.Sockets.Inet_Addr (Group);
   begin
      if Address.Family /= GNAT.Sockets.Family_Inet
        or else Address.Sin_V4 (1) not in 224 .. 239
      then
         raise Constraint_Error with "group must be an IPv4 multicast address";
      end if;
      if Port = 0 then
         raise Constraint_Error with "port must be in 1 .. 65535";
      end if;

      Beacon.Transport.UDP.Open (T, Group, Port);
   end Open;

end Ambient_Light.Network;
