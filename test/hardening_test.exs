defmodule Bloccs.Web.HardeningTest do
  use Bloccs.Web.ConnCase

  test "custom mount uses scoped assets and loads JavaScript through the browser pipeline", %{
    conn: conn
  } do
    html = get(conn, "/admin/ops") |> html_response(200)
    assert html =~ "/admin/ops/assets/app.js?v="
    assert html =~ ~s(data-live-path="/socket")
    resp = get(conn, "/admin/ops/assets/app.js")
    assert resp.status == 200
    assert get_resp_header(resp, "cache-control") == ["private, no-cache"]
  end

  test "disabled panels and events are denied on the server", %{conn: conn} do
    for action <- ~w(messages metrics coverage) do
      {:ok, view, html} = live(conn, "/admin/ops/networks/missing/#{action}")
      assert html =~ "Access denied"
      assert render_click(view, "coverage_record", %{}) =~ "Access denied"
    end
  end

  test "runtime signals count separately from stage completions" do
    alias Bloccs.Web.Telemetry.Collector

    for {category, kind} <- [
          producer: :backpressure,
          producer: :enqueue_lost,
          join: :timeout,
          dispatch: :error,
          request: :stop
        ] do
      :telemetry.execute([:bloccs, category, kind], %{}, %{network: :signal_test, outcome: :reply})
    end

    frame = Collector.snapshot(:signal_test)
    assert frame.nodes == %{}
    assert map_size(frame.signals) == 5
    assert frame.signals[{:request, :reply}] == 1
    assert frame.signals[{:producer, :enqueue_lost}] == 1
  end

  test "overload emits an explicit loss notification" do
    alias Bloccs.Web.Telemetry.Collector
    old = Application.fetch_env(:bloccs_web, :max_backlog)
    handler = make_ref()

    on_exit(fn ->
      :telemetry.detach(handler)

      case old do
        :error -> Application.delete_env(:bloccs_web, :max_backlog)
        {:ok, value} -> Application.put_env(:bloccs_web, :max_backlog, value)
      end
    end)

    :telemetry.attach(
      handler,
      [:bloccs_web, :collector, :dropped],
      fn _, m, meta, pid -> send(pid, {:loss, m, meta}) end,
      self()
    )

    Application.put_env(:bloccs_web, :max_backlog, 0)
    Collector.record(Collector, :loss_test, {:start, :n})
    assert_receive {:loss, %{count: 1}, %{network: :loss_test}}
    assert Collector.snapshot(:loss_test).nodes == %{}
  end
end
