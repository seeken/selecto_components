defmodule SelectoComponents.ExportSnapshotStructsTest do
  use ExUnit.Case, async: true
  alias SelectoComponents.ExportSnapshots

  test "safe data structs round-trip through snapshot blobs" do
    data = %{
      date: ~D[2026-12-03],
      time: ~T[10:30:00],
      timestamp: ~U[2026-12-03 10:30:00Z],
      query: %Selecto{domain: %{}, config: %{}, set: %{}}
    }

    assert {:ok, ^data} = data |> ExportSnapshots.encode_term() |> ExportSnapshots.decode_term()
  end

  test "struct traversal still refuses callbacks and live handles" do
    for unsafe <- [fn -> :private end, self(), make_ref()] do
      data = %Selecto{config: %{nested: [%{unsafe: unsafe}]}}
      assert_raise ArgumentError, fn -> ExportSnapshots.encode_term(data) end
      assert {:error, :invalid_blob} = ExportSnapshots.decode_term(:erlang.term_to_binary(data))
    end
  end
end
