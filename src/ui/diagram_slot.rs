//! A spacer whose preferred size is not a minimum.
//!
//! `gtk::Box` reports its size request as both the minimum and the natural
//! size, so a diagram shaped by the layout curve would raise the window's
//! minimum and force a scroll or a clipped picture at small sizes. The diagram
//! is optional: the curve's size is what it *wants*, not what the window must
//! give it. This widget reports the same number as its natural size only, so a
//! grid can allocate less when the window is tight and the picture shrinks
//! through `Gtk.Picture:can-shrink` instead of pushing the window wider.
//!
//! It draws nothing: the panel's `Gtk.Picture` is an overlay child on top.

use std::cell::Cell;

use gtk4 as gtk;
use gtk4::glib;
use gtk4::prelude::*;
use gtk4::subclass::prelude::*;

mod imp {
    use super::*;

    #[derive(Default)]
    pub struct DiagramSlot {
        pub width: Cell<i32>,
        pub height: Cell<i32>,
    }

    #[glib::object_subclass]
    impl ObjectSubclass for DiagramSlot {
        const NAME: &'static str = "PuzzleTimerDiagramSlot";
        type Type = super::DiagramSlot;
        type ParentType = gtk::Widget;
    }

    impl ObjectImpl for DiagramSlot {}

    impl WidgetImpl for DiagramSlot {
        fn measure(&self, orientation: gtk::Orientation, _for_size: i32) -> (i32, i32, i32, i32) {
            let natural = match orientation {
                gtk::Orientation::Horizontal => self.width.get(),
                _ => self.height.get(),
            };
            // No baseline: the slot does not carry text.
            (0, natural, -1, -1)
        }

        fn snapshot(&self, _snapshot: &gtk::Snapshot) {}
    }
}

glib::wrapper! {
    pub struct DiagramSlot(ObjectSubclass<imp::DiagramSlot>)
        @extends gtk::Widget,
        @implements gtk::Accessible, gtk::Buildable, gtk::ConstraintTarget;
}

impl DiagramSlot {
    pub fn new() -> Self {
        glib::Object::builder().build()
    }

    /// The space the diagram would like; the grid may give it less.
    pub fn set_preferred_size(&self, width: f64, height: f64) {
        let width = width.max(0.0).round() as i32;
        let height = height.max(0.0).round() as i32;
        if width == self.imp().width.get() && height == self.imp().height.get() {
            return;
        }
        self.imp().width.set(width);
        self.imp().height.set(height);
        self.queue_resize();
    }
}
