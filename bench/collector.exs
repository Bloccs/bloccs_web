# Run with mix run bench/collector.exs. This measures collector ingress alone.
alias Bloccs.Web.Telemetry.Collector
pid = Process.whereis(Collector)
lost = :atomics.new(1, [])

:ok =
  :telemetry.attach(
    :bench_loss,
    [:bloccs_web, :collector, :dropped],
    fn _, _, _, counter -> :atomics.add(counter, 1, 1) end,
    lost
  )

for subscribers <- [0, 2], count <- [1_000, 10_000, 100_000] do
  id = :"bench_#{subscribers}_#{count}"
  parent = self()

  readers =
    for _ <- List.duplicate(nil, subscribers) do
      Task.async(fn ->
        Phoenix.PubSub.subscribe(Bloccs.Web.PubSub, Collector.topic(id))
        send(parent, :ready)

        receive do
          {:bloccs_frame, ^id, _} ->
            receive do
              :done -> :ok
            end
        after
          3000 -> raise "missing local frame"
        end
      end)
    end

  Enum.each(readers, fn _ ->
    receive do
      :ready -> :ok
    end
  end)

  :atomics.put(lost, 1, 0)
  start = System.monotonic_time(:microsecond)

  samples =
    for i <- 1..100 do
      for _ <- 1..div(count, 100), do: Collector.record(pid, id, {:stop, :test, 1.0, :ok})
      {:message_queue_len, q} = Process.info(pid, :message_queue_len)
      {:memory, m} = Process.info(pid, :memory)
      {us, _} = :timer.tc(fn -> Collector.snapshot(id) end)
      Process.sleep(max(0, div(start + i * 10000 - System.monotonic_time(:microsecond), 1000)))
      {q, m, us}
    end

  elapsed = System.monotonic_time(:microsecond) - start
  total = Collector.snapshot(id).nodes.test.completed
  drops = :atomics.get(lost, 1)
  true = total + drops == count
  {_, remaining} = Process.info(pid, :message_queue_len)

  IO.inspect(
    {subscribers, count, elapsed, total, drops, Enum.max(Enum.map(samples, &elem(&1, 0))),
     Enum.max(Enum.map(samples, &elem(&1, 1))),
     Enum.at(Enum.sort(Enum.map(samples, &elem(&1, 2))), 94), remaining},
    label:
      "subscribers,target,elapsed_us,completed,dropped,peak_queue,peak_bytes,snapshot_p95_us,remaining"
  )

  for t <- readers do
    send(t.pid, :done)
    Task.await(t)
  end
end
