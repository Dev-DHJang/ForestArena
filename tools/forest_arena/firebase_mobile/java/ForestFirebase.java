package com.godot.game;

import com.google.firebase.FirebaseApp;
import com.google.firebase.FirebaseOptions;
import com.google.firebase.auth.FirebaseAuth;
import com.google.firebase.auth.FirebaseUser;
import java.util.Collections;
import java.util.Set;
import org.godotengine.godot.Godot;
import org.godotengine.godot.plugin.GodotPlugin;
import org.godotengine.godot.plugin.SignalInfo;
import org.godotengine.godot.plugin.UsedByGodot;

/** Optional Godot v2 plugin. Only Firebase Auth manages persistent credentials. */
public final class ForestFirebase extends GodotPlugin {
    private final SignalInfo finished = new SignalInfo(
        "auth_finished", String.class, String.class, String.class, String.class);
    private FirebaseAuth auth;
    private boolean creating;
    private volatile boolean closed;

    public ForestFirebase(Godot godot) { super(godot); }

    @Override public String getPluginName() { return "ForestFirebase"; }
    @Override public Set<SignalInfo> getPluginSignals() { return Collections.singleton(finished); }
    @Override public void onMainDestroy() { closed = true; }
    @UsedByGodot public String apiOrigin() { return BuildConfig.CLOUD_API; }

    private FirebaseAuth auth() {
        if (auth != null) return auth;
        String project = BuildConfig.CLOUD_FIREBASE_PROJECT;
        FirebaseApp app;
        try {
            app = FirebaseApp.getInstance(project);
        } catch (IllegalStateException missing) {
            FirebaseOptions options = new FirebaseOptions.Builder()
                .setApplicationId(BuildConfig.CLOUD_FIREBASE_APP)
                .setApiKey(BuildConfig.CLOUD_FIREBASE_KEY)
                .setProjectId(project).build();
            app = FirebaseApp.initializeApp(getContext(), options, project);
        }
        auth = FirebaseAuth.getInstance(app);
        return auth;
    }

    @UsedByGodot public void requestToken(String id, boolean create, boolean refresh) {
        runOnUiThread(() -> {
            if (closed) return;
            try {
                FirebaseUser user = auth().getCurrentUser();
                if (user != null) {
                    readToken(id, user, refresh);
                } else if (!create || creating) {
                    finish(id, "", "", "guest_required");
                } else {
                    creating = true;
                    auth.signInAnonymously().addOnCompleteListener(task -> {
                        creating = false;
                        if (closed) return;
                        if (!task.isSuccessful() || task.getResult().getUser() == null) {
                            finish(id, "", "", "authentication_failed");
                            return;
                        }
                        readToken(id, task.getResult().getUser(), false);
                    });
                }
            } catch (RuntimeException error) {
                creating = false;
                finish(id, "", "", "authentication_unavailable");
            }
        });
    }

    private void readToken(String id, FirebaseUser user, boolean refresh) {
        user.getIdToken(refresh).addOnCompleteListener(task -> {
            if (closed) return;
            String token = task.isSuccessful() ? task.getResult().getToken() : null;
            FirebaseUser current = auth.getCurrentUser();
            if (token == null || current == null || !user.getUid().equals(current.getUid())) {
                finish(id, "", "", "authentication_failed");
            } else {
                finish(id, user.getUid(), token, "");
            }
        });
    }

    private void finish(String id, String uid, String token, String error) {
        if (!closed) emitSignal(finished, id, uid, token, error);
    }
}
