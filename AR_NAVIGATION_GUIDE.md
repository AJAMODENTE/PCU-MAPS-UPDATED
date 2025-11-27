# AR Navigation Feature

## Overview
The PCU Maps app now includes an AR (Augmented Reality) Live View navigation feature similar to Google Maps, allowing users to navigate using real-world camera view with overlaid directions.

## How to Use AR Navigation

### Method 1: During Active Navigation
1. Start navigation to any destination using the regular map interface
2. When navigation is active, look for the **purple AR button** with the AR icon (view_in_ar) on the right side of the screen
3. Tap the AR button to switch to AR Live View mode
4. The camera will open showing:
   - **Direction Arrow**: A blue circular compass showing the direction to your destination
   - **Distance Display**: Shows destination name, distance, and current navigation instruction
   - **Destination Indicator**: Red pulsing circle when you're close to your destination (within 100m)
   - **Compass**: Bottom right corner showing your orientation

### Method 2: Direct AR Navigation from POI Selection
1. Long press on any Point of Interest (POI) in the search results or quick access list
2. A dialog will appear with navigation options:
   - **Regular Navigation**: Traditional map-based navigation
   - **AR Navigation**: Direct AR Live View navigation
3. Select "AR Navigation" to calculate the route and open AR view immediately

### AR View Features

#### Visual Elements
- **Blue Direction Arrow**: Rotates to point toward your destination, with pulsing animation
- **Distance & Instructions**: Real-time updates showing:
  - Destination name with location pin emoji (📍)
  - Distance in meters with ruler emoji (📏)
  - Turn-by-turn instructions with directional emojis (⬆️ ⬅️ ➡️ 🔄)
- **Destination Marker**: Red pulsing circle appears when close to destination
- **Compass**: Shows current bearing and orientation

#### Controls
- **Exit Button**: Top right corner to close AR view and return to map
- **Automatic Updates**: Real-time location and bearing updates

#### Instructions Examples
- "🚶 Start your journey"
- "⬆️ Continue straight on Road (150m)"
- "➡️ Turn right on Road (75m)"
- "🎯 Destination is 25m ahead"
- "🎯 You have arrived!"

## Technical Features

### Smart Navigation
- **Route Following**: AR view follows the pre-calculated route from the offline routing system
- **Progress Tracking**: Monitors your progress along the route
- **Dynamic Instructions**: Updates instructions based on your current position
- **Bearing Calculation**: Real-time compass bearing to destination

### Permissions Required
- **Camera**: Required for AR camera preview
- **Location**: Required for GPS positioning and navigation

### Accessibility
- **Permission Handling**: Graceful permission requests and error handling
- **Loading States**: Clear loading indicators during initialization
- **Error Messages**: Helpful feedback if AR navigation cannot be started

## Integration Points

### From Map Navigation
- AR button appears automatically during active navigation
- Seamless transition between map and AR views
- Route data is preserved when switching modes

### From POI Search
- Long press any search result or quick access POI
- Choose between regular or AR navigation
- Automatic route calculation for AR mode

### Return to Map
- Tap the X button in AR view to return to map navigation
- Navigation continues normally on the map
- Route and progress are maintained

## Future Enhancements
- Landmark recognition and labeling
- Multiple destination support
- Voice navigation in AR mode
- Indoor navigation support
- Improved visual indicators for complex intersections

## Troubleshooting

### Camera Issues
- Ensure camera permissions are granted
- Check if camera is being used by another app
- Restart the app if camera fails to initialize

### Location Issues
- Verify location permissions are enabled
- Ensure GPS is turned on
- Check for good GPS signal (outdoor usage recommended)

### Performance
- AR mode uses more battery due to camera and GPS usage
- Close other apps if performance is poor
- Use in good lighting conditions for better camera visibility