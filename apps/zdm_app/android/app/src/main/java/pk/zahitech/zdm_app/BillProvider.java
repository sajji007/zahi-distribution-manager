package pk.zahitech.zdm_app;

import android.app.Activity;
import android.content.ClipData;
import android.content.ContentProvider;
import android.content.ContentValues;
import android.content.Context;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.database.Cursor;
import android.database.MatrixCursor;
import android.net.Uri;
import android.os.ParcelFileDescriptor;
import android.provider.OpenableColumns;
import java.io.File;
import java.io.FileNotFoundException;
import java.util.ArrayList;
import java.util.List;

/** Gives WhatsApp the bill pictures in cache/bills (read only, nothing else). */
public class BillProvider extends ContentProvider {

    /** Opens WhatsApp at [phone] (923...) with the picture. False: no WhatsApp here. */
    static boolean send(Activity activity, String path, String phone) {
        List<Intent> found = new ArrayList<>();
        Uri uri = new Uri.Builder().scheme("content").authority(activity.getPackageName() + ".bills")
                .appendPath(new File(path).getName()).build();
        for (String app : new String[] {"com.whatsapp", "com.whatsapp.w4b"}) {
            try {
                activity.getPackageManager().getPackageInfo(app, 0);
            } catch (PackageManager.NameNotFoundException e) {
                continue;
            }
            Intent i = new Intent(Intent.ACTION_SEND).setType("image/png").setPackage(app);
            i.putExtra(Intent.EXTRA_STREAM, uri);
            i.setClipData(ClipData.newRawUri("", uri));
            i.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
            if (phone != null) i.putExtra("jid", phone + "@s.whatsapp.net");
            activity.grantUriPermission(app, uri, Intent.FLAG_GRANT_READ_URI_PERMISSION);
            found.add(i);
        }
        if (found.isEmpty()) return false;
        Intent go = found.get(0);
        if (found.size() > 1) {
            // Both WhatsApp and WhatsApp Business: the person picks one.
            go = Intent.createChooser(go, null);
            go.putExtra(Intent.EXTRA_INITIAL_INTENTS, new Intent[] {found.get(1)});
        }
        activity.startActivity(go);
        return true;
    }

    private File file(Uri uri) throws FileNotFoundException {
        Context c = getContext();
        String name = uri.getLastPathSegment();
        if (c == null || name == null || !name.matches("[A-Za-z0-9_.-]+") || !name.endsWith(".png")) {
            throw new FileNotFoundException();
        }
        return new File(new File(c.getCacheDir(), "bills"), name);
    }

    @Override
    public boolean onCreate() {
        return true;
    }

    @Override
    public ParcelFileDescriptor openFile(Uri uri, String mode) throws FileNotFoundException {
        if (!"r".equals(mode)) throw new FileNotFoundException();
        return ParcelFileDescriptor.open(file(uri), ParcelFileDescriptor.MODE_READ_ONLY);
    }

    @Override
    public String getType(Uri uri) {
        return "image/png";
    }

    @Override
    public Cursor query(Uri uri, String[] projection, String selection, String[] args, String sort) {
        String[] cols = projection != null ? projection : new String[] {OpenableColumns.DISPLAY_NAME, OpenableColumns.SIZE};
        MatrixCursor out = new MatrixCursor(cols);
        try {
            File f = file(uri);
            MatrixCursor.RowBuilder row = out.newRow();
            for (String col : cols) {
                row.add(OpenableColumns.DISPLAY_NAME.equals(col) ? f.getName() : OpenableColumns.SIZE.equals(col) ? (Object) f.length() : null);
            }
        } catch (FileNotFoundException e) {
            // Unknown picture: no rows.
        }
        return out;
    }

    @Override
    public Uri insert(Uri uri, ContentValues values) {
        throw new UnsupportedOperationException();
    }

    @Override
    public int delete(Uri uri, String selection, String[] args) {
        throw new UnsupportedOperationException();
    }

    @Override
    public int update(Uri uri, ContentValues values, String selection, String[] args) {
        throw new UnsupportedOperationException();
    }
}
