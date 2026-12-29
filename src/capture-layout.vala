// Places the buttons around the selection like Flameshot does: below, right, above, then left.
// Sides without room are skipped, and the buttons go inside when no side has room.
namespace Gd.CaptureLayout {
    public struct Box {
        public int x;
        public int y;
        public int w;
        public int h;

        public Box intersect (Box o) {
            var left = int.max (x, o.x);
            var top = int.max (y, o.y);
            return { left, top, int.max (0, int.min (x + w, o.x + o.w) - left), int.max (0, int.min (y + h, o.y + o.h) - top) };
        }
    }

    public struct Spot {
        public int x;
        public int y;
    }

    public Spot[] place (Box selection, Box area, int count, int size, int gap) {
        var spots = new Spot[count];
        var used = 0;
        var step = size + gap;
        var reach = size + 2 * gap;
        var r = at_least (selection.intersect (area), area, size);

        while (used < count) {
            var below = r.y + r.h + reach <= area.y + area.h;
            var above = r.y - reach >= area.y;
            var right = r.x + r.w + reach <= area.x + area.w;
            var left = r.x - reach >= area.x;
            if (!below && !above && !right && !left) {
                place_inside (spots, ref used, selection.intersect (area), area, count, size, gap);
                break;
            }

            var per_row = (r.w + gap) / step;
            var per_column = (r.h + gap) / step;
            var corners = (count - used - 2 * (per_row + per_column)).clamp (0, 4);
            var most = (left ? 1 : 0) + (right ? 1 : 0);
            var top_corners = int.min (corners, most);
            var bottom_corners = int.min (corners - top_corners, most);

            if (below)
                line (spots, ref used, int.min (per_row + bottom_corners, count - used), r.x + r.w / 2, r.y + r.h + gap, area.x, area.w, size, gap, false);
            if (right)
                line (spots, ref used, int.min (per_column, count - used), r.y + r.h / 2, r.x + r.w + gap, area.y, area.h, size, gap, true);
            if (above)
                line (spots, ref used, int.min (per_row + top_corners, count - used), r.x + r.w / 2, r.y - step, area.x, area.w, size, gap, false);
            if (left)
                line (spots, ref used, int.min (per_column, count - used), r.y + r.h / 2, r.x - step, area.y, area.h, size, gap, true);

            r = Box () { x = r.x - step, y = r.y - step, w = r.w + 2 * step, h = r.h + 2 * step }.intersect (area);
        }
        return spots;
    }

    private Box at_least (Box r, Box area, int size) {
        var w = int.max (r.w, size);
        var h = int.max (r.h, size);
        return {
            (r.x - (w - r.w) / 2).clamp (area.x, int.max (area.x, area.x + area.w - w)),
            (r.y - (h - r.h) / 2).clamp (area.y, int.max (area.y, area.y + area.h - h)),
            w, h
        };
    }

    private void line (Spot[] spots, ref int used, int count, int center, int across, int start, int length, int size, int gap, bool vertical) {
        if (count <= 0)
            return;
        var total = count * size + (count - 1) * gap;
        var along = (center - total / 2).clamp (start, int.max (start, start + length - total));
        for (var i = 0; i < count; i++) {
            spots[used++] = vertical ? Spot () { x = across, y = along } : Spot () { x = along, y = across };
            along += size + gap;
        }
    }

    // Starts over inside the selection, so buttons from an unfinished ring cannot overlap these
    private void place_inside (Spot[] spots, ref int used, Box selection, Box area, int count, int size, int gap) {
        var step = size + gap;
        var r = selection;
        var fits = r.w >= step && r.h / step >= (count + r.w / step - 1) / (r.w / step);
        if (!fits)
            r = area;
        used = 0;
        var per_row = int.max (1, r.w / step);
        var y = r.y + r.h - step;
        while (used < count) {
            line (spots, ref used, int.min (per_row, count - used), r.x + r.w / 2, y, area.x, area.w, size, gap, false);
            y -= step;
        }
    }
}
