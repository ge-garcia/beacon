package body Beacon.Topic is

   -------------------
   -- Bounded_Queue --
   -------------------

   protected type Bounded_Queue is
      --  Sets the delivery mode. Create_Subscriber calls it once, before
      --  the first Push.
      procedure Set_Mode (M : Delivery_Mode);
      --  Push barrier: always open for Best_Effort. Open when not full
      --  for Reliable.
      entry Push (Msg : Message_Type);
      procedure Try_Push (Msg : Message_Type; Accepted : out Boolean);
      entry Pop (Msg : out Message_Type);
      procedure Try_Pop (Msg : out Message_Type; Success : out Boolean);
      function Count return Natural;
      function Drop_Count return Natural;
   private
      Mode  : Delivery_Mode := Reliable;
      Q     : Ring.Queue_Type := Ring.Empty_Queue;
      Drops : Natural := 0;
      --  Ring.Is_Full (Q) and Ring.Is_Empty (Q), for the barriers. Jorvik
      --  (Pure_Barriers) does not let a barrier call a function.
      Full  : Boolean := False;
      Empty : Boolean := True;
      --  Sets Full and Empty from Q. Each operation that changes Q must
      --  call it last.
      procedure Update_Barriers;
   end Bounded_Queue;

   protected body Bounded_Queue is

      procedure Set_Mode (M : Delivery_Mode) is
      begin
         Mode := M;
      end Set_Mode;

      procedure Update_Barriers is
      begin
         Full  := Ring.Is_Full (Q);
         Empty := Ring.Is_Empty (Q);
      end Update_Barriers;

      entry Push (Msg : Message_Type)
        when Mode = Best_Effort or else not Full
      is
         Dropped : Boolean;
      begin
         if Mode = Best_Effort then
            Ring.Push_Dropping_Oldest (Q, Msg, Dropped);
            if Dropped then
               Drops := Drops + 1;
            end if;
         else
            Ring.Push (Q, Msg);
         end if;
         Update_Barriers;
      end Push;

      procedure Try_Push (Msg : Message_Type; Accepted : out Boolean) is
         Dropped : Boolean;
      begin
         if Mode = Best_Effort then
            Ring.Push_Dropping_Oldest (Q, Msg, Dropped);
            if Dropped then
               Drops := Drops + 1;
            end if;
            Accepted := True;
         elsif Ring.Is_Full (Q) then
            Accepted := False;
         else
            Ring.Push (Q, Msg);
            Accepted := True;
         end if;
         Update_Barriers;
      end Try_Push;

      entry Pop (Msg : out Message_Type) when not Empty is
      begin
         Ring.Pop (Q, Msg);
         Update_Barriers;
      end Pop;

      procedure Try_Pop (Msg : out Message_Type; Success : out Boolean) is
      begin
         Success := not Ring.Is_Empty (Q);
         if Success then
            Ring.Pop (Q, Msg);
         end if;
         Update_Barriers;
      end Try_Pop;

      function Count return Natural is (Ring.Count (Q));
      function Drop_Count return Natural is (Drops);

   end Bounded_Queue;

   --------------
   -- Registry --
   --------------

   --  Fixed table of queues. Create_Subscriber takes the next queue at
   --  startup. The table is not protected on purpose. See the package spec.
   Queues          : array (1 .. Max_Subscribers) of Bounded_Queue;
   Registered      : Natural := 0;
   Publisher_Taken : Boolean := False;

   ---------------
   -- Publisher --
   ---------------

   function Has_Publisher return Boolean is (Publisher_Taken);
   function Is_Created (P : Publisher) return Boolean is (P.Created);

   procedure Create_Publisher (P : in out Publisher) is
   begin
      Publisher_Taken := True;
      P.Created := True;
   end Create_Publisher;

   procedure Publish (P : Publisher; Msg : Message_Type) is
      pragma Unreferenced (P);  --  P is used only by the precondition
   begin
      for I in 1 .. Registered loop
         Queues (I).Push (Msg);
      end loop;
   end Publish;

   procedure Try_Publish
     (P         : Publisher;
      Msg       : Message_Type;
      Delivered : out Boolean)
   is
      pragma Unreferenced (P);
      Accepted : Boolean;
   begin
      Delivered := True;
      for I in 1 .. Registered loop
         Queues (I).Try_Push (Msg, Accepted);
         Delivered := Delivered and Accepted;
      end loop;
   end Try_Publish;

   ----------------
   -- Subscriber --
   ----------------

   function Subscriber_Count return Natural is (Registered);
   function Is_Registered (S : Subscriber) return Boolean is (S.Id /= 0);

   procedure Create_Subscriber (S : in out Subscriber) is
   begin
      Registered := Registered + 1;
      Queues (Registered).Set_Mode (S.Mode);
      S.Id := Registered;
   end Create_Subscriber;

   procedure Receive (S : in out Subscriber; Msg : out Message_Type) is
   begin
      Queues (S.Id).Pop (Msg);
   end Receive;

   procedure Try_Receive
     (S       : in out Subscriber;
      Msg     : out Message_Type;
      Success : out Boolean) is
   begin
      Queues (S.Id).Try_Pop (Msg, Success);
   end Try_Receive;

   function Pending (S : Subscriber) return Natural is
     (if S.Id = 0 then 0 else Queues (S.Id).Count);
   function Dropped (S : Subscriber) return Natural is
     (if S.Id = 0 then 0 else Queues (S.Id).Drop_Count);

end Beacon.Topic;
