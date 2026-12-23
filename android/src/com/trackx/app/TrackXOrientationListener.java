package com.trackx.app;

import android.hardware.SensorManager;
import android.view.OrientationEventListener;

public final class TrackXOrientationListener extends OrientationEventListener {
    private final MainActivity activity;
    private int lastBucket = 0;

    public TrackXOrientationListener(MainActivity activity) {
        super(activity, SensorManager.SENSOR_DELAY_FASTEST);
        this.activity = activity;
    }

    @Override
    public void onOrientationChanged(int orientation) {
        if (orientation == ORIENTATION_UNKNOWN) return;
        int bucket = 0;
        if (orientation >= 315 || orientation < 45) bucket = 0;
        else if (orientation >= 45 && orientation < 135) bucket = 90;
        else if (orientation >= 135 && orientation < 225) bucket = 180;
        else bucket = 270;
        if (bucket != lastBucket) {
            lastBucket = bucket;
            activity.pushRotation(bucket);
        }
    }
}
