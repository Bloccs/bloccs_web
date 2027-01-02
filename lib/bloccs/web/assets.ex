defmodule Bloccs.Web.Assets do
  @moduledoc """
  Serves the dashboard's own precompiled `app.css` / `app.js` from
  `priv/static/assets`, so the host needs no `Plug.Static` configuration and the
  bundles can't collide with the host's own assets.

  The mount serves an allowlisted filename on GET. Only requests carrying
  the current content version receive long-lived private caching.
  """

  @behaviour Plug

  @types %{
    "app.css" => "text/css",
    "app.js" => "application/javascript",
    "mark.svg" => "image/svg+xml"
  }

  def version(file) when is_map_key(@types, file) do
    Path.join(:code.priv_dir(:bloccs_web), "static/assets/#{file}")
    |> File.read!()
    |> :erlang.md5()
    |> Base.url_encode64(padding: false)
  end

  @impl true
  def init(opts), do: opts

  @impl true
  def call(%Plug.Conn{path_info: path_info} = conn, _opts) do
    serve(conn, List.last(path_info))
  end

  defp serve(conn, file) when is_binary(file) do
    case Map.fetch(@types, file) do
      {:ok, content_type} ->
        path = Path.join(:code.priv_dir(:bloccs_web), "static/assets/#{Path.basename(file)}")

        if File.regular?(path) do
          conn = Plug.Conn.fetch_query_params(conn)

          cache =
            if conn.query_params["v"] == version(file),
              do: "private, max-age=31536000, immutable",
              else: "private, no-cache"

          # Only these fixed read-only files contain no user data.
          conn
          |> Plug.Conn.put_private(:plug_skip_csrf_protection, true)
          |> Plug.Conn.put_resp_header("content-type", content_type)
          |> Plug.Conn.put_resp_header("cache-control", cache)
          |> Plug.Conn.send_file(200, path)
          |> Plug.Conn.halt()
        else
          not_found(conn)
        end

      :error ->
        not_found(conn)
    end
  end

  defp serve(conn, _), do: not_found(conn)

  defp not_found(conn) do
    conn
    |> Plug.Conn.send_resp(404, "not found")
    |> Plug.Conn.halt()
  end
end
