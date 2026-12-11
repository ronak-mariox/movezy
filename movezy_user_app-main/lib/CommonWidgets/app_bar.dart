import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:movezy_user_app/Utils/AppColors/app_colors.dart';



/// [light]: the redesign's light peach → white header (use dark text/icons on
/// it). Default keeps the original solid orange for screens not yet restyled.
Widget commonAppBar({required Widget child, required double height, required BuildContext context, bool light = false}){
     return Container(
       height: height,
       width: MediaQuery.of(context).size.width,
       decoration:  BoxDecoration(
         color: light ? null : AppColors.appColor,
         gradient: light
             ? const LinearGradient(
                 begin: Alignment.topCenter,
                 end: Alignment.bottomCenter,
                 colors: [Color(0xFFFFEDE2), Color(0xFFFFF8F4)],
               )
             : null,
         borderRadius: BorderRadius.only(bottomRight: Radius.circular(20), bottomLeft: Radius.circular(20)),
       ),
       child: Stack(
         children: [
           child,
         ],
       ),
     );
  }