defmodule TriviaBuzzerWeb.ErrorHelpers do
  @moduledoc """
  Conveniences for translating error messages.
  """

  @doc """
  Translates an error message using gettext.
  """
  def translate_error({msg, opts}) do
    # Because the error messages are defined inside Ecto, they are translated
    # dynamically, in the "errors" domain. The :count option is set by Ecto and
    # indicates we should also apply plural rules.
    if count = opts[:count] do
      Gettext.dngettext(TriviaBuzzerWeb.Gettext, "errors", msg, msg, count, opts)
    else
      Gettext.dgettext(TriviaBuzzerWeb.Gettext, "errors", msg, opts)
    end
  end
end
