#include <gtk/gtk.h>

static void on_clicked (GtkButton *button, gpointer data) {
  (void) button;
  gtk_label_set_text (GTK_LABEL (data), "clicked");
}

static void activate (GtkApplication *app, gpointer user_data) {
  GtkWidget *window;
  GtkWidget *box;
  GtkWidget *label;
  GtkWidget *entry;
  GtkWidget *button;
  GtkWidget *draw;
  (void) user_data;

  window = gtk_application_window_new (app);
  gtk_window_set_title (GTK_WINDOW (window), "Ports GTK");
  gtk_window_set_default_size (GTK_WINDOW (window), 320, 200);
  box = gtk_box_new (GTK_ORIENTATION_VERTICAL, 8);
  gtk_window_set_child (GTK_WINDOW (window), box);
  label = gtk_label_new ("Ports GTK");
  entry = gtk_entry_new ();
  button = gtk_button_new_with_label ("Press");
  draw = gtk_drawing_area_new ();
  gtk_widget_set_size_request (draw, 64, 64);
  g_signal_connect (button, "clicked", G_CALLBACK (on_clicked), label);
  gtk_box_append (GTK_BOX (box), label);
  gtk_box_append (GTK_BOX (box), entry);
  gtk_box_append (GTK_BOX (box), button);
  gtk_box_append (GTK_BOX (box), draw);
  gtk_window_present (GTK_WINDOW (window));
}

int main (int argc, char **argv) {
  GtkApplication *app = gtk_application_new ("io.wawona.ports.gtk-hello", G_APPLICATION_DEFAULT_FLAGS);
  g_signal_connect (app, "activate", G_CALLBACK (activate), NULL);
  int status = g_application_run (G_APPLICATION (app), argc, argv);
  g_object_unref (app);
  return status;
}
