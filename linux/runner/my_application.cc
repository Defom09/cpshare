#include "my_application.h"

#include <flutter_linux/flutter_linux.h>
#ifdef GDK_WINDOWING_X11
#include <gdk/gdkx.h>
#endif

#include "flutter/generated_plugin_registrant.h"

struct _MyApplication {
  GtkApplication parent_instance;
  char** dart_entrypoint_arguments;
  FlMethodChannel* system_channel;
  gboolean system_ready;
  gboolean pending_inbox;
};

G_DEFINE_TYPE(MyApplication, my_application, GTK_TYPE_APPLICATION)

static void open_inbox(GSimpleAction*, GVariant*, gpointer data) {
  auto* self = MY_APPLICATION(data);
  g_application_activate(G_APPLICATION(self));
  if (self->system_ready && self->system_channel) {
    fl_method_channel_invoke_method(self->system_channel, "openInbox", nullptr,
                                   nullptr, nullptr, nullptr);
  } else {
    self->pending_inbox = TRUE;
  }
}

static gboolean hide_window(GtkWidget* window, GdkEvent*, gpointer) {
  gtk_widget_hide(window);
  return TRUE;
}

static const gchar* argument_string(FlValue* args, const gchar* key) {
  FlValue* value = args ? fl_value_lookup_string(args, key) : nullptr;
  return value && fl_value_get_type(value) == FL_VALUE_TYPE_STRING
      ? fl_value_get_string(value) : "";
}

static gboolean quit_application(gpointer data) {
  g_application_quit(G_APPLICATION(data));
  return G_SOURCE_REMOVE;
}

static void system_method(FlMethodChannel*, FlMethodCall* call, gpointer data) {
  auto* self = MY_APPLICATION(data);
  const gchar* method = fl_method_call_get_name(call);
  FlValue* args = fl_method_call_get_args(call);
  g_autoptr(FlValue) result = nullptr;
  if (g_str_equal(method, "initialize")) {
    self->system_ready = TRUE;
    result = fl_value_new_bool(self->pending_inbox);
    self->pending_inbox = FALSE;
  } else if (g_str_equal(method, "notify")) {
    g_autoptr(GNotification) notification = g_notification_new(argument_string(args, "title"));
    g_notification_set_body(notification, argument_string(args, "body"));
    g_autoptr(GIcon) icon = g_themed_icon_new("folder-download-symbolic");
    g_notification_set_icon(notification, icon);
    g_notification_set_priority(notification, G_NOTIFICATION_PRIORITY_HIGH);
    g_notification_set_default_action(notification, "app.inbox");
    g_application_send_notification(G_APPLICATION(self), argument_string(args, "id"), notification);
  } else if (g_str_equal(method, "connection")) {
    // Desktop server stays alive while its window is hidden.
  } else if (g_str_equal(method, "addQuickAccess")) {
    gchar* argv[] = {const_cast<gchar*>("gnome-extensions"), const_cast<gchar*>("enable"),
                    const_cast<gchar*>("cp-share@local.cpshare"), nullptr};
    gint status = -1;
    g_autoptr(GError) error = nullptr;
    g_autofree gchar* stderr_text = nullptr;
    gboolean spawned = g_spawn_sync(nullptr, argv, nullptr, G_SPAWN_SEARCH_PATH, nullptr,
                                   nullptr, nullptr, &stderr_text, &status, &error);
    result = fl_value_new_string(spawned && status == 0
        ? "CP Share is available in GNOME Quick Settings."
        : "Install the desktop integration, then log out and back in to load the Quick Settings button.");
  } else if (g_str_equal(method, "notificationSettings")) {
    g_autoptr(GError) error = nullptr;
    if (!g_spawn_command_line_async("gnome-control-center notifications", &error)) {
      result = fl_value_new_string("Open system Settings → Notifications → CP Share.");
    } else {
      result = fl_value_new_string("Manage CP Share notifications in system Settings.");
    }
  } else if (g_str_equal(method, "quit")) {
    g_idle_add(quit_application, self);
  } else {
    fl_method_call_respond_not_implemented(call, nullptr);
    return;
  }
  fl_method_call_respond_success(call, result, nullptr);
}

// Called when first Flutter frame received.
static void first_frame_cb(MyApplication* self, FlView* view) {
  gtk_widget_show(gtk_widget_get_toplevel(GTK_WIDGET(view)));
}

// Implements GApplication::activate.
static void my_application_activate(GApplication* application) {
  MyApplication* self = MY_APPLICATION(application);
  GtkWindow* existing = gtk_application_get_active_window(GTK_APPLICATION(application));
  if (existing) {
    gtk_widget_show(GTK_WIDGET(existing));
    gtk_window_present(existing);
    return;
  }
  GtkWindow* window =
      GTK_WINDOW(gtk_application_window_new(GTK_APPLICATION(application)));

  // Use a header bar when running in GNOME as this is the common style used
  // by applications and is the setup most users will be using (e.g. Ubuntu
  // desktop).
  // If running on X and not using GNOME then just use a traditional title bar
  // in case the window manager does more exotic layout, e.g. tiling.
  // If running on Wayland assume the header bar will work (may need changing
  // if future cases occur).
  gboolean use_header_bar = TRUE;
#ifdef GDK_WINDOWING_X11
  GdkScreen* screen = gtk_window_get_screen(window);
  if (GDK_IS_X11_SCREEN(screen)) {
    const gchar* wm_name = gdk_x11_screen_get_window_manager_name(screen);
    if (g_strcmp0(wm_name, "GNOME Shell") != 0) {
      use_header_bar = FALSE;
    }
  }
#endif
  if (use_header_bar) {
    GtkHeaderBar* header_bar = GTK_HEADER_BAR(gtk_header_bar_new());
    gtk_widget_show(GTK_WIDGET(header_bar));
    gtk_header_bar_set_title(header_bar, "CP Share");
    gtk_header_bar_set_show_close_button(header_bar, TRUE);
    gtk_window_set_titlebar(window, GTK_WIDGET(header_bar));
  } else {
    gtk_window_set_title(window, "CP Share");
  }

  gtk_window_set_default_size(window, 1280, 720);
  g_signal_connect(window, "delete-event", G_CALLBACK(hide_window), self);

  g_autoptr(FlDartProject) project = fl_dart_project_new();
  fl_dart_project_set_dart_entrypoint_arguments(
      project, self->dart_entrypoint_arguments);

  FlView* view = fl_view_new(project);
  GdkRGBA background_color;
  // Background defaults to black, override it here if necessary, e.g. #00000000
  // for transparent.
  gdk_rgba_parse(&background_color, "#000000");
  fl_view_set_background_color(view, &background_color);
  gtk_widget_show(GTK_WIDGET(view));
  gtk_container_add(GTK_CONTAINER(window), GTK_WIDGET(view));

  // Show the window when Flutter renders.
  // Requires the view to be realized so we can start rendering.
  g_signal_connect_swapped(view, "first-frame", G_CALLBACK(first_frame_cb),
                           self);
  gtk_widget_realize(GTK_WIDGET(view));

  fl_register_plugins(FL_PLUGIN_REGISTRY(view));
  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  self->system_channel = fl_method_channel_new(
      fl_engine_get_binary_messenger(fl_view_get_engine(view)),
      "local.cpshare/system", FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(self->system_channel, system_method, self, nullptr);

  gtk_widget_grab_focus(GTK_WIDGET(view));
}

// Implements GApplication::local_command_line.
static gboolean my_application_local_command_line(GApplication* application,
                                                  gchar*** arguments,
                                                  int* exit_status) {
  MyApplication* self = MY_APPLICATION(application);
  // Strip out the first argument as it is the binary name.
  self->dart_entrypoint_arguments = g_strdupv(*arguments + 1);

  g_autoptr(GError) error = nullptr;
  if (!g_application_register(application, nullptr, &error)) {
    g_warning("Failed to register: %s", error->message);
    *exit_status = 1;
    return TRUE;
  }

  g_application_activate(application);
  *exit_status = 0;

  return TRUE;
}

// Implements GApplication::startup.
static void my_application_startup(GApplication* application) {
  // MyApplication* self = MY_APPLICATION(object);

  // Perform any actions required at application startup.

  G_APPLICATION_CLASS(my_application_parent_class)->startup(application);
  g_autoptr(GSimpleAction) action = g_simple_action_new("inbox", nullptr);
  g_signal_connect(action, "activate", G_CALLBACK(open_inbox), application);
  g_action_map_add_action(G_ACTION_MAP(application), G_ACTION(action));
}

// Implements GApplication::shutdown.
static void my_application_shutdown(GApplication* application) {
  // MyApplication* self = MY_APPLICATION(object);

  // Perform any actions required at application shutdown.

  G_APPLICATION_CLASS(my_application_parent_class)->shutdown(application);
}

// Implements GObject::dispose.
static void my_application_dispose(GObject* object) {
  MyApplication* self = MY_APPLICATION(object);
  g_clear_pointer(&self->dart_entrypoint_arguments, g_strfreev);
  g_clear_object(&self->system_channel);
  G_OBJECT_CLASS(my_application_parent_class)->dispose(object);
}

static void my_application_class_init(MyApplicationClass* klass) {
  G_APPLICATION_CLASS(klass)->activate = my_application_activate;
  G_APPLICATION_CLASS(klass)->local_command_line =
      my_application_local_command_line;
  G_APPLICATION_CLASS(klass)->startup = my_application_startup;
  G_APPLICATION_CLASS(klass)->shutdown = my_application_shutdown;
  G_OBJECT_CLASS(klass)->dispose = my_application_dispose;
}

static void my_application_init(MyApplication* self) {}

MyApplication* my_application_new() {
  // Set the program name to the application ID, which helps various systems
  // like GTK and desktop environments map this running application to its
  // corresponding .desktop file. This ensures better integration by allowing
  // the application to be recognized beyond its binary name.
  g_set_prgname(APPLICATION_ID);
  g_set_application_name("CP Share");

  return MY_APPLICATION(g_object_new(my_application_get_type(),
                                     "application-id", APPLICATION_ID, "flags",
                                     G_APPLICATION_DEFAULT_FLAGS, nullptr));
}
