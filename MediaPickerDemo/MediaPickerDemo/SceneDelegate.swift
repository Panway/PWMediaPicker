//
//  SceneDelegate.swift
//  MediaPickerDemo
//
//  Created by pan on 2026/11/30.
//

import UIKit

class SceneDelegate: UIResponder, UIWindowSceneDelegate {

    var window: UIWindow?


    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        // storyboard 已经把首页装进 window，这里再包一层导航控制器，方便演示 push 的接法。
        // 极少数情况下 window 还没建好，等下一个 runloop 再试一次。
        if !wrapRootInNavigationController() {
            DispatchQueue.main.async { [weak self] in
                _ = self?.wrapRootInNavigationController()
            }
        }
        _ = scene
    }

    /// 把 storyboard 给的首页塞进 UINavigationController，导航栏先藏起来（首页不需要）。
    @discardableResult
    private func wrapRootInNavigationController() -> Bool {
        guard let window,
              let root = window.rootViewController,
              !(root is UINavigationController) else { return false }

        let navigationController = UINavigationController(rootViewController: root)
        navigationController.setNavigationBarHidden(true, animated: false)
        window.rootViewController = navigationController
        return true
    }

    func sceneDidDisconnect(_ scene: UIScene) {
        // Called as the scene is being released by the system.
        // This occurs shortly after the scene enters the background, or when its session is discarded.
        // Release any resources associated with this scene that can be re-created the next time the scene connects.
        // The scene may re-connect later, as its session was not necessarily discarded (see `application:didDiscardSceneSessions` instead).
    }

    func sceneDidBecomeActive(_ scene: UIScene) {
        // Called when the scene has moved from an inactive state to an active state.
        // Use this method to restart any tasks that were paused (or not yet started) when the scene was inactive.
    }

    func sceneWillResignActive(_ scene: UIScene) {
        // Called when the scene will move from an active state to an inactive state.
        // This may occur due to temporary interruptions (ex. an incoming phone call).
    }

    func sceneWillEnterForeground(_ scene: UIScene) {
        // Called as the scene transitions from the background to the foreground.
        // Use this method to undo the changes made on entering the background.
    }

    func sceneDidEnterBackground(_ scene: UIScene) {
        // Called as the scene transitions from the foreground to the background.
        // Use this method to save data, release shared resources, and store enough scene-specific state information
        // to restore the scene back to its current state.
    }


}

