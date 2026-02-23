defmodule SheetworkWeb.Router do
  use SheetworkWeb, :router

  pipeline :browser do
    plug :accepts, ["html"]
    plug :fetch_session
    plug :fetch_live_flash
    plug :put_root_layout, html: {SheetworkWeb.Layouts, :root}
    plug :protect_from_forgery
    plug :put_secure_browser_headers
  end

  pipeline :api do
    plug :accepts, ["json"]
  end

  import Backpex.Router

  scope "/admin", SheetworkWeb do
    pipe_through :browser
    backpex_routes()

    get "/", PageController, :admin_redirect

    live_session :admin, on_mount: Backpex.InitAssigns do
      live_resources "/weeks", Admin.WeekLive
      live_resources "/quotes", Admin.QuoteLive
      live_resources "/tags", Admin.TagLive
      live_resources "/days", Admin.DayLive
      live_resources "/insertions", Admin.InsertionLive
      live_resources "/insertion-items", Admin.InsertionItemLive
      live "/inspect", Admin.WeekInspectIndexLive
      live "/inspect/:start_date", Admin.WeekInspectLive
    end
  end

  scope "/", SheetworkWeb do
    pipe_through :browser

    get "/", PageController, :home
    get "/hello.pdf", PdfController, :hello
    live "/worksheets", WorksheetIndexLive
    get "/worksheets/:category/:name", PdfController, :show
    live "/worksheets/:category/:name/view", WorksheetLive
  end

  # Other scopes may use custom stacks.
  # scope "/api", SheetworkWeb do
  #   pipe_through :api
  # end

  # Enable LiveDashboard and Swoosh mailbox preview in development
  if Application.compile_env(:sheetwork, :dev_routes) do
    # If you want to use the LiveDashboard in production, you should put
    # it behind authentication and allow only admins to access it.
    # If your application does not have an admins-only section yet,
    # you can use Plug.BasicAuth to set up some basic authentication
    # as long as you are also using SSL (which you should anyway).
    import Phoenix.LiveDashboard.Router

    scope "/dev" do
      pipe_through :browser

      live_dashboard "/dashboard", metrics: SheetworkWeb.Telemetry
      forward "/mailbox", Plug.Swoosh.MailboxPreview
    end
  end
end
