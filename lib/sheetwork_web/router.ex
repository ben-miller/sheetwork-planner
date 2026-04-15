defmodule SheetworkWeb.Router do
  @moduledoc false

  use SheetworkWeb, :router

  import SheetworkWeb.UserAuth

  pipeline :browser do
    plug :accepts, ["html"]
    plug :fetch_session
    plug :fetch_live_flash
    plug :put_root_layout, html: {SheetworkWeb.Layouts, :root}
    plug :protect_from_forgery
    plug :put_secure_browser_headers
    plug :fetch_current_scope_for_user
  end

  pipeline :api do
    plug :accepts, ["json"]
  end

  # API pipeline with session-based authentication.
  # The React SPA shares the browser session cookie, so this works out of the box.
  pipeline :authenticated_api do
    plug :accepts, ["json"]
    plug :fetch_session
    plug :fetch_current_scope_for_user
    plug :require_authenticated_user_api
  end

  import Backpex.Router

  ## Authentication routes — declared before the SPA catch-all so they are reachable.

  scope "/", SheetworkWeb do
    pipe_through [:browser, :redirect_if_user_is_authenticated]

    get "/users/register", UserRegistrationController, :new
    post "/users/register", UserRegistrationController, :create
  end

  scope "/", SheetworkWeb do
    pipe_through [:browser]

    get "/users/log-in", UserSessionController, :new
    get "/users/log-in/:token", UserSessionController, :confirm
    post "/users/log-in", UserSessionController, :create
    get "/users/log-out", UserSessionController, :delete
    delete "/users/log-out", UserSessionController, :delete
  end

  scope "/", SheetworkWeb do
    pipe_through [:browser, :require_authenticated_user]

    get "/users/settings", UserSettingsController, :edit
    put "/users/settings", UserSettingsController, :update
    get "/users/settings/confirm-email/:token", UserSettingsController, :confirm_email
  end

  ## API routes (require authentication)

  scope "/api", SheetworkWeb.Api do
    pipe_through :authenticated_api

    get  "/weeks/:start_date", WeekController, :show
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
    post "/log-error", ConfigController, :log_error
    get  "/template/snapshots",               TemplateRoutineController, :snapshots
    get  "/template",                         TemplateRoutineController, :index
    post   "/template/routines",              TemplateRoutineController, :create
    put    "/template/routines/:id",          TemplateRoutineController, :update
    delete "/template/routines/:id",          TemplateRoutineController, :delete
    put    "/template/routines/:id/position", TemplateRoutineController, :reposition
  end

  scope "/admin", SheetworkWeb do
    pipe_through [:browser, :require_authenticated_user]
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
    pipe_through [:browser, :require_authenticated_user]

    get "/pdfjs/viewer", PdfViewerController, :show
    get "/hello.pdf", PdfController, :hello
    get "/pdf/range", PdfController, :range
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

  # Public landing page — unauthenticated visitors see the landing;
  # authenticated users are handed to the SPA. Must come before the catch-all.
  scope "/", SheetworkWeb do
    pipe_through :browser
    get "/", PageController, :index
  end

  # SPA catch-all — must be declared last so it doesn't shadow any real routes.
  scope "/", SheetworkWeb do
    pipe_through [:browser, :require_authenticated_user]
    get "/*path", PageController, :spa
  end
end
