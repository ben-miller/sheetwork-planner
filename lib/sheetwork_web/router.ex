defmodule SheetworkWeb.Router do
  @moduledoc false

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

  scope "/api", SheetworkWeb.Api do
    pipe_through :api
    get  "/weeks/current", WeekController, :current
    get  "/weeks/:start_date", WeekController, :show
    get  "/weeks", WeekController, :index
    post "/weeks", WeekController, :create
    put  "/weeks/:start_date/quote", WeekController, :update_quote
    get  "/weeks/:start_date/slot-targets", WeekController, :show_slot_targets
    put  "/weeks/:start_date/slot-targets", WeekController, :update_slot_targets
    get  "/default-day-tags", ConfigController, :show
    put  "/default-day-tags", ConfigController, :update
    get  "/tags", ConfigController, :tags
    get  "/default-quote", ConfigController, :show_quote
    put  "/default-quote", ConfigController, :update_quote
    get  "/slot-tracks", ConfigController, :slot_tracks
    get  "/slot-registry", ConfigController, :show_slot_registry
    put  "/slot-registry", ConfigController, :update_slot_registry
    delete "/slot-registry/:name", ConfigController, :delete_slot_track
    get  "/default-slot-targets", ConfigController, :show_default_slot_targets
    put  "/default-slot-targets", ConfigController, :update_default_slot_targets
    get  "/app-settings", ConfigController, :show_app_settings
    put  "/app-settings", ConfigController, :update_app_settings
    get    "/documents",          DocumentController, :index
    post   "/documents",          DocumentController, :create
    get    "/documents/:id",      DocumentController, :show
    put    "/documents/:id",      DocumentController, :update
    delete "/documents/:id",      DocumentController, :delete
    get    "/documents/:id/pdf",  DocumentController, :pdf
    get  "/template/snapshots",                 TemplateRoutineController, :snapshots
    get  "/template",                          TemplateRoutineController, :index
    post   "/template/routines",                 TemplateRoutineController, :create
    put    "/template/routines/:id",             TemplateRoutineController, :update
    delete "/template/routines/:id",             TemplateRoutineController, :delete
    put    "/template/routines/:id/position",    TemplateRoutineController, :reposition
  end

  scope "/admin", SheetworkWeb do
    pipe_through :browser
    backpex_routes()

    get "/", PageController, :admin_redirect

    live_session :admin, on_mount: Backpex.InitAssigns do
      live_resources "/weeks", Admin.WeekLive
      live_resources "/tags", Admin.TagLive
      live_resources "/day-tags", Admin.DayTagRegistryLive
      live_resources "/days", Admin.DayLive
      live_resources "/slot-tracks", Admin.SlotTrackLive
      live "/inspect", Admin.WeekInspectIndexLive
      live "/inspect/:start_date", Admin.WeekInspectLive
    end
  end

  scope "/", SheetworkWeb do
    pipe_through :browser

    get "/hello.pdf", PdfController, :hello
    live "/worksheets", WorksheetIndexLive
    get "/worksheets/:category/:name", PdfController, :show
    live "/worksheets/:category/:name/view", WorksheetLive
  end

  if Application.compile_env(:sheetwork, :dev_routes) do
    import Phoenix.LiveDashboard.Router

    scope "/dev" do
      pipe_through :browser

      live_dashboard "/dashboard", metrics: SheetworkWeb.Telemetry
      forward "/mailbox", Plug.Swoosh.MailboxPreview
    end
  end

  # SPA catch-all — must be declared last so it doesn't shadow any real routes.
  scope "/", SheetworkWeb do
    pipe_through :browser
    get "/", PageController, :spa
    get "/*path", PageController, :spa
  end
end
