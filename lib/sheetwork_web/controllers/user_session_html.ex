defmodule SheetworkWeb.UserSessionHTML do
  use SheetworkWeb, :html

  embed_templates "user_session_html/*"

  defp local_mail_adapter? do
    Application.get_env(:sheetwork, Sheetwork.Mailer)[:adapter] == Swoosh.Adapters.Local
  end
end
